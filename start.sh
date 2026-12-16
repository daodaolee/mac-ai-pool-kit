#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# 补充 macOS 常见安装路径（避免刚装完 OrbStack/Docker 未重开终端找不到 docker 命令）
export PATH="$HOME/.orbstack/bin:/Applications/OrbStack.app/Contents/MacOS/xbin:/Applications/Docker.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

# ------------------------- 通用工具（零外部依赖，仅用 macOS 自带命令） -------------------------

gen_random_hex() {
  local bytes="${1:-16}"
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex "$bytes"
  else
    LC_ALL=C od -An -N"$bytes" -tx1 /dev/urandom | tr -d ' \n'
  fi
}

# 安全写入 .env 中的指定 KEY=VALUE（不依赖 GNU sed / python3）
set_env_value() {
  local file="$1"
  local key="$2"
  local val="$3"
  local tmp="${file}.tmp.$$"
  awk -v k="$key" -v v="$val" '
    BEGIN { found = 0 }
    $0 ~ "^[[:space:]]*" k "=" {
      print k "=" v
      found = 1
      next
    }
    { print }
    END {
      if (!found) print k "=" v
    }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
  chmod 600 "$file"
}

# 安全替换文件中的占位字符串（字面匹配，不依赖 GNU sed）
replace_literal() {
  local file="$1"
  local old="$2"
  local new="$3"
  local tmp="${file}.tmp.$$"
  awk -v o="$old" -v n="$new" '
    {
      idx = index($0, o)
      while (idx > 0) {
        $0 = substr($0, 1, idx - 1) n substr($0, idx + length(o))
        idx = index($0, o)
      }
      print
    }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
  chmod 600 "$file"
}

read_env_value() {
  local file="$1"
  local key="$2"
  if [ ! -f "$file" ]; then
    return 0
  fi
  awk -v k="$key" '
    $0 ~ "^[[:space:]]*" k "=" {
      line = $0
      sub("^[[:space:]]*" k "=", "", line)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
      gsub(/^["\047]|["\047]$/, "", line)
      val = line
    }
    END { if (val != "") print val }
  ' "$file"
}

read_cliproxy_key() {
  local file="cliproxy/config.yaml"
  if [ ! -f "$file" ]; then
    return 0
  fi
  awk '
    /^[[:space:]]*api-keys:[[:space:]]*$/ { in_keys = 1; next }
    in_keys && /^[[:space:]]*-[[:space:]]*/ {
      line = $0
      sub(/^[[:space:]]*-[[:space:]]*/, "", line)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
      gsub(/^["\047]|["\047]$/, "", line)
      if (line != "") {
        print line
        exit
      }
    }
    in_keys && /^[^[:space:]#]/ { in_keys = 0 }
  ' "$file"
}

# ------------------------- Docker / OrbStack 裸机预检与自动拉起 -------------------------

wait_for_docker() {
  local max_wait="${1:-60}"
  local elapsed=0
  while [ "$elapsed" -lt "$max_wait" ]; do
    if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
      return 0
    fi
    if [ $((elapsed % 6)) -eq 0 ]; then
      echo "⏳ 正在等待 Docker 引擎就绪... (${elapsed}s/${max_wait}s)"
    fi
    sleep 2
    elapsed=$((elapsed + 2))
  done
  return 1
}

try_launch_docker_app() {
  if [ "$(uname -s)" != "Darwin" ]; then
    return 1
  fi
  if [ -d "/Applications/OrbStack.app" ]; then
    echo "🚀 检测到已安装 OrbStack，正在自动启动..."
    open -a OrbStack >/dev/null 2>&1 || true
    return 0
  elif [ -d "/Applications/Docker.app" ]; then
    echo "🚀 检测到已安装 Docker Desktop，正在自动启动..."
    open -a Docker >/dev/null 2>&1 || true
    return 0
  fi
  return 1
}

print_docker_install_guide() {
  cat <<'EOF'
❌ 未检测到 Docker 环境（OrbStack / Docker Desktop）。

本交付包所有服务（New API / CLIProxyAPI / muse2api / Cloudflare Tunnel）均在容器内运行，
宿主机 **无需安装** Python、Go、Chrome 或 ffmpeg，只需安装 OrbStack 即可：

  👉 方式 1（最简单，无需 Homebrew）：
     浏览器访问 https://orbstack.dev 下载 macOS 安装包（.dmg），拖入 Applications 后打开一次。

  👉 方式 2（如果本机已安装 Homebrew）：
     brew install --cask orbstack && open -a OrbStack

安装并启动 OrbStack 后，重新运行：
  ./start.sh --all
EOF
}

ensure_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    if try_launch_docker_app; then
      if ! wait_for_docker 60; then
        echo "❌ 已尝试打开容器引擎，但 60 秒内仍未就绪。请切到 OrbStack / Docker 窗口完成首次初始化后重试。"
        exit 1
      fi
    else
      print_docker_install_guide
      exit 1
    fi
  elif ! docker info >/dev/null 2>&1; then
    if try_launch_docker_app; then
      if ! wait_for_docker 60; then
        echo "❌ Docker 守护进程在 60 秒内未就绪，请检查 OrbStack / Docker Desktop 窗口状态后重试。"
        exit 1
      fi
    else
      echo "❌ Docker 守护进程未运行，请先启动 OrbStack 或 Docker Desktop 后重试。"
      exit 1
    fi
  fi

  if ! docker compose version >/dev/null 2>&1; then
    echo "❌ 当前 Docker 缺少 docker compose 插件，请更新 OrbStack 或 Docker Desktop 后重试。"
    exit 1
  fi
}

# ------------------------- 首次运行初始化（目录 + .env + 随机密钥） -------------------------

init_files() {
  mkdir -p data/new-api data/cliproxy-auth data/muse2api

  # 1. 初始化 .env
  if [ ! -f ".env" ]; then
    if [ ! -f ".env.example" ]; then
      echo "❌ 缺少 .env.example 文件，无法初始化配置。"
      exit 1
    fi
    cp .env.example .env
    chmod 600 .env
    echo "✅ 首次运行：已从 .env.example 自动生成 .env"
  fi

  # 2. 若 MUSE2API_API_KEY 为空或仍是占位符，自动生成强随机密钥
  local muse_key
  muse_key="$(read_env_value ".env" "MUSE2API_API_KEY")"
  if [ -z "$muse_key" ] || [[ "$muse_key" == *"change-me"* ]] || [[ "$muse_key" == *"your_secret"* ]]; then
    muse_key="m2a_$(gen_random_hex 16)"
    set_env_value ".env" "MUSE2API_API_KEY" "$muse_key"
    echo "🔑 已自动生成随机 MUSE2API_API_KEY（已写入 .env）：${muse_key}"
  fi

  # 3. 初始化 cliproxy/config.yaml
  if [ ! -f "cliproxy/config.yaml" ]; then
    if [ ! -f "cliproxy/config.yaml.example" ]; then
      echo "❌ 缺少 cliproxy/config.yaml.example 文件，无法初始化 CLIProxyAPI 配置。"
      exit 1
    fi
    cp cliproxy/config.yaml.example cliproxy/config.yaml
    chmod 600 cliproxy/config.yaml
    echo "✅ 首次运行：已从 cliproxy/config.yaml.example 自动生成 cliproxy/config.yaml"
  fi

  # 4. 若 cliproxy/config.yaml 仍含占位密钥，自动替换为强随机密钥
  if grep -q "sk-cliproxy-change-me" "cliproxy/config.yaml"; then
    local cpa_key
    cpa_key="sk-cliproxy-$(gen_random_hex 16)"
    replace_literal "cliproxy/config.yaml" "sk-cliproxy-change-me" "$cpa_key"
    echo "🔑 已自动生成随机 CLIProxyAPI API Key（已写入 cliproxy/config.yaml）：${cpa_key}"
  fi
}

print_keys() {
  local muse_key cpa_key
  muse_key="$(read_env_value ".env" "MUSE2API_API_KEY")"
  cpa_key="$(read_cliproxy_key)"
  echo "================ 当前自动生成的内网对接密钥 ================"
  echo "  CLIProxyAPI API Key : ${cpa_key:-<未初始化，请先运行 ./start.sh --all>}"
  echo "  muse2api API Key    : ${muse_key:-<未初始化，请先运行 ./start.sh --all>}"
  echo "============================================================"
}

print_summary() {
  local mode="$1"
  local new_api_port cliproxy_port muse_port
  new_api_port="$(read_env_value ".env" "NEW_API_PORT")"
  cliproxy_port="$(read_env_value ".env" "CLIPROXY_PORT")"
  muse_port="$(read_env_value ".env" "MUSE2API_PORT")"
  new_api_port="${new_api_port:-23000}"
  cliproxy_port="${cliproxy_port:-23003}"
  muse_port="${muse_port:-23002}"

  echo ""
  echo "✅ 服务启动完成！"
  echo "------------------------------------------------------------"
  echo "🌐 本机浏览器访问："
  echo "  • New API 管理后台 : http://localhost:${new_api_port}"
  if [ "$mode" = "all" ]; then
    echo "  • CLIProxyAPI 端口 : http://localhost:${cliproxy_port}/v1"
    echo "  • muse2api 管理后台: http://localhost:${muse_port}"
  fi
  echo ""
  if [ "$mode" = "all" ]; then
    echo "🔗 New API 后台「添加渠道」请使用容器内网 Base URL："
    echo "  • CLIProxyAPI : http://cliproxyapi:8317"
    echo "  • muse2api    : http://muse2api:23002"
    echo ""
    print_keys
    echo ""
    echo "👉 下一步常用命令："
    echo "  ./start.sh --claude-login   # 授权登录 Claude 订阅号"
    echo "  ./start.sh --codex-login    # 授权登录 ChatGPT / Codex 订阅号"
    echo "  ./start.sh --status         # 查看所有容器运行状态"
    echo "  ./start.sh --logs           # 查看实时日志"
  else
    echo "👉 常用命令："
    echo "  ./start.sh --all            # 一键拉起全套 4 个服务"
    echo "  ./start.sh --status         # 查看运行状态"
    echo "  ./start.sh --logs           # 查看实时日志"
  fi
  echo "------------------------------------------------------------"
}

print_help() {
  cat <<'EOF'
用法：./start.sh [选项]

启动模式：
  (无参数)               仅启动核心 New API 网关
  --tunnel               启动 New API + Cloudflare Tunnel（需先在 .env 填写 TUNNEL_TOKEN）
  --all                  一键拉起全部 4 个服务（New API + CLIProxyAPI + muse2api + Cloudflare Tunnel）
                         若 .env 中 TUNNEL_TOKEN 留空，将自动先启动前 3 个本地服务

号源 OAuth 登录（CLIProxyAPI）：
  --claude-login         触发容器内 Claude OAuth 登录（回调端口 54545）
  --codex-login          触发容器内 Codex / ChatGPT OAuth 登录（回调端口 1455）
  --codex-device-login   触发容器内 Codex 设备码登录（无需本地回调端口）

运维命令：
  --status               查看所有容器运行状态与健康检查
  --logs [服务名]        查看实时日志（可选服务名：new-api / cliproxyapi / muse2api / cloudflared）
  --keys                 查看当前自动生成的 CLIProxyAPI 与 muse2api API Key
  --stop                 停止并移除所有容器（./data 下的持久化数据全部保留）
  -h, --help             显示本帮助信息
EOF
}

# ------------------------- 主流程分发 -------------------------

CMD="${1:-}"

case "$CMD" in
  -h|--help)
    print_help
    exit 0
    ;;
  --keys)
    print_keys
    exit 0
    ;;
  --status)
    ensure_docker
    docker compose --profile all ps
    echo ""
    print_keys
    exit 0
    ;;
  --logs)
    ensure_docker
    shift
    docker compose --profile all logs -f --tail=100 "$@"
    exit 0
    ;;
  --stop)
    ensure_docker
    echo "🛑 正在停止所有容器（./data 数据将保留）..."
    docker compose --profile all down
    echo "✅ 已全部停止。"
    exit 0
    ;;
  --claude-login)
    ensure_docker
    init_files
    echo "🚀 确保 CLIProxyAPI 容器已运行..."
    docker compose --profile proxy up -d
    echo ""
    echo "🔐 正在发起 Claude OAuth 登录..."
    echo "👉 请将终端输出的授权链接复制到 Mac 浏览器中打开并登录；"
    echo "   登录完成后会自动回调 http://localhost:54545/callback 并写入 ./data/cliproxy-auth。"
    echo ""
    docker compose exec -it cliproxyapi /CLIProxyAPI/CLIProxyAPI -claude-login -no-browser
    exit 0
    ;;
  --codex-login)
    ensure_docker
    init_files
    echo "🚀 确保 CLIProxyAPI 容器已运行..."
    docker compose --profile proxy up -d
    echo ""
    echo "🔐 正在发起 Codex / ChatGPT OAuth 登录..."
    echo "👉 请将终端输出的授权链接复制到 Mac 浏览器中打开并登录；"
    echo "   登录完成后会自动回调 http://localhost:1455/auth/callback 并写入 ./data/cliproxy-auth。"
    echo "   （如果回调受限，也可改用 ./start.sh --codex-device-login 走设备码登录）"
    echo ""
    docker compose exec -it cliproxyapi /CLIProxyAPI/CLIProxyAPI -codex-login -no-browser
    exit 0
    ;;
  --codex-device-login)
    ensure_docker
    init_files
    echo "🚀 确保 CLIProxyAPI 容器已运行..."
    docker compose --profile proxy up -d
    echo ""
    echo "🔐 正在发起 Codex 设备码登录..."
    echo ""
    docker compose exec -it cliproxyapi /CLIProxyAPI/CLIProxyAPI -codex-device-login
    exit 0
    ;;
  --tunnel)
    ensure_docker
    init_files
    TUNNEL_TOKEN="$(read_env_value ".env" "TUNNEL_TOKEN")"
    if [ -z "$TUNNEL_TOKEN" ]; then
      echo "❌ 启用 Cloudflare Tunnel 失败：请先编辑 .env 文件填写 TUNNEL_TOKEN=..."
      exit 1
    fi
    echo "🚀 正在启动 New API + Cloudflare Tunnel..."
    docker compose --profile tunnel up -d
    print_summary "tunnel"
    exit 0
    ;;
  --all)
    ensure_docker
    init_files
    TUNNEL_TOKEN="$(read_env_value ".env" "TUNNEL_TOKEN")"
    if [ -n "$TUNNEL_TOKEN" ]; then
      echo "🚀 正在一键拉起全部 4 个服务（New API + CLIProxyAPI + muse2api + Cloudflare Tunnel）..."
      echo "   （首次构建 muse2api 镜像约需 1-3 分钟，后续启动秒开）"
      docker compose --profile all up -d --build
    else
      echo "⚠️  检测到 .env 中 TUNNEL_TOKEN 当前为空："
      echo "   本次先为您拉起前 3 个本地服务（New API + CLIProxyAPI + muse2api）；"
      echo "   待您在 Cloudflare 建好隧道并将 Token 填入 .env 后，再重新执行 ./start.sh --all 即可自动补起公网隧道！"
      echo ""
      echo "🚀 正在启动 New API + CLIProxyAPI + muse2api（首次构建 muse2api 镜像约需 1-3 分钟）..."
      docker compose --profile proxy --profile muse up -d --build
    fi
    print_summary "all"
    exit 0
    ;;
  "")
    ensure_docker
    init_files
    echo "🚀 正在启动核心 New API 网关..."
    docker compose up -d
    print_summary "base"
    exit 0
    ;;
  *)
    echo "❌ 未知参数：$CMD"
    echo ""
    print_help
    exit 1
    ;;
esac
