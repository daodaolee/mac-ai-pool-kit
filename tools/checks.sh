# Sourced by start.sh. These probes require macOS plutil and curl.

json_value() {
  plutil -extract "$1" raw -expect "$2" -o - -- - 2>/dev/null
}

local_port() {
  local port
  port="$(read_env_value .env "$1")"
  port="${!1-${port:-$2}}"
  if [[ "$port" =~ ^[0-9]{1,5}$ ]] && [ "$port" -ge 1 ] && [ "$port" -le 65535 ]; then
    printf '%s\n' "$port"
  fi
}

local_json() {
  [ -n "$1" ] && curl -qfsS --max-time 3 --noproxy '*' "http://127.0.0.1:$1$2" 2>/dev/null
}

new_api_setup() {
  local body port
  port="$(local_port NEW_API_PORT 23000)"
  body="$(local_json "$port" /api/status)" || return 1
  [ "$(printf '%s' "$body" | json_value success bool)" = true ] || return 1
  printf '%s' "$body" | json_value data.setup bool
}

compose_running() {
  local id
  id="$(docker compose --profile all ps -q "$1" 2>/dev/null)" || return 1
  [ -n "$id" ] && [ "$(docker inspect --format '{{.State.Running}}' "$id" 2>/dev/null)" = true ]
}

start_all() {
  local mode="$1" force="$2" setup="" attempt port
  docker compose --profile proxy --profile muse up -d --build new-api cliproxyapi muse2api
  print_summary all

  if [ "$force" != '--force-tunnel' ]; then
    for attempt in {1..10}; do
      setup="$(new_api_setup)" && break
      sleep 1
    done
    if [ "$setup" != true ]; then
      if compose_running cloudflared; then
        docker compose --profile tunnel stop cloudflared
      fi
      port="$(local_port NEW_API_PORT 23000)"
      echo "⚠️ 隧道已暂停：尚未确认 New API 管理员初始化。"
      echo "   请在本机打开 http://localhost:${port:-23000}/setup 完成初始化，再运行 ./start.sh --tunnel。"
      return 0
    fi
  fi

  local token
  token="$(read_env_value .env TUNNEL_TOKEN)"
  if [ -z "${TUNNEL_TOKEN-$token}" ]; then
    echo "⚠️ 隧道待配置：请在 .env 填入 TUNNEL_TOKEN 后运行 ./start.sh --tunnel。"
    [ "$mode" = --all ]
    return $?
  fi
  if [ "$force" = '--force-tunnel' ]; then
    echo "⚠️ 本次跳过管理员初始化检查。"
  fi
  docker compose --profile tunnel up -d --no-deps cloudflared
  echo "✅ 已启动隧道容器。请运行 ./start.sh --doctor 核对公网路由。"
}

muse_status() {
  local port body count status browser
  port="$(local_port MUSE2API_PORT 23002)"
  if ! body="$(local_json "$port" /readyz)" ||
     ! count="$(printf '%s' "$body" | json_value accounts integer)" ||
     ! status="$(printf '%s' "$body" | json_value status string)" ||
     ! browser="$(printf '%s' "$body" | json_value browser_running bool)" ||
     ! [[ "$count" =~ ^[0-9]+$ && "$status" =~ ^(ready|no_account)$ ]]; then
    echo "❌ Muse /readyz 不可用。请检查本地 muse2api 容器。"
    return 1
  fi
  if [ "$count" -gt 0 ]; then
    echo "✅ Muse 已启用账号 $count 个，状态 ${status}，浏览器进程 ${browser}。"
  else
    echo "⚠️ Muse 已启用账号 $count 个，状态 ${status}，浏览器进程 ${browser}。"
  fi
}

public_probe() {
  local response base="$1" result code kind body
  if ! [[ "$base" =~ ^https://[[:alnum:]][[:alnum:].-]*(:[0-9]+)?/?$ ]]; then
    echo "❌ MUSE2API_PUBLIC_BASE 应为 HTTPS 主机地址。"
    return 1
  fi
  base="${base%/}"
  result=0
  if response="$(curl -qsS --max-time 8 -w '\n%{http_code}' "$base/api/status" 2>/dev/null)" &&
     [ "${response##*$'\n'}" = 200 ] &&
     [ "$(printf '%s' "${response%$'\n'*}" | json_value success bool)" = true ]; then
    echo "✅ 公网 /api/status 返回 200 且 success=true。"
  else
    echo "❌ 公网 /api/status 未返回预期响应。请核对域名、TLS、隧道连接与 New API 路由。"
    result=1
  fi
  if ! response="$(curl -qsS --max-time 8 -w '\n%{http_code} %{content_type}' "$base/v1/media/__doctor_probe__.png" 2>/dev/null)"; then
    echo "❌ 公网媒体探针连接失败。请核对 DNS、TLS 和隧道连接。"
    return 1
  fi
  body="${response%$'\n'*}"
  code="${response##*$'\n'}"
  kind="${code#* }"
  code="${code%% *}"
  if [ "$code" = 404 ] && [[ "$kind" == application/json* ]] &&
     { [ "$(printf '%s' "$body" | json_value error.message string)" = '文件不存在' ] ||
       [ "$(printf '%s' "$body" | json_value detail string)" = '文件不存在' ]; }; then
    echo "✅ 公网媒体探针命中 muse2api（404 JSON：文件不存在）。"
  else
    echo "❌ 公网媒体探针 HTTP $code 未收到 muse2api 的文件不存在 JSON。"
    echo "   Cloudflare Published applications：把 ^/v1/media/.* → http://muse2api:23002 调到同主机的 http://new-api:3000 路由之前。"
    result=1
  fi
  return "$result"
}

doctor() {
  local pm service id state check key count base result=0
  if pm="$(pmset -g custom 2>/dev/null)"; then
    for check in 'sleep 0' 'autorestart 1'; do
      if printf '%s\n' "$pm" | awk -v check="$check" '
        /^[^[:space:]]/ { ac = ($0 == "AC Power:") }
        ac && $1 " " $2 == check { found=1 }
        END { exit !found }
      '; then
        echo "✅ Mac 插电电源设置 ${check}。"
      else
        echo "⚠️ Mac 插电电源未检测到 ${check}，见 README 第 2 步。"
      fi
    done
  else
    echo "⚠️ 无法读取 pmset 电源设置。"
  fi
  for check in .env cliproxy/config.yaml; do
    if [ -f "$check" ]; then
      echo "✅ $check 存在。"
    else
      echo "❌ $check 缺失，请运行 ./start.sh --all 生成。"
      result=1
    fi
  done
  key="$(read_env_value .env MUSE2API_API_KEY)"
  if [[ -n "$key" && "$key" != *change-me* && "$key" != *your_secret* ]]; then
    echo "✅ muse2api 密钥已配置。"
  else
    echo "❌ muse2api 密钥待生成。"
    result=1
  fi
  key="$(read_cliproxy_key)"
  if [[ -n "$key" && "$key" != *change-me* ]]; then
    echo "✅ CLIProxyAPI 密钥已配置。"
  else
    echo "❌ CLIProxyAPI 密钥待生成。"
    result=1
  fi
  if docker info >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    echo "✅ Docker 引擎与 Compose 就绪。"
    for service in new-api cliproxyapi muse2api cloudflared; do
      id="$(docker compose --profile all ps -aq "$service" 2>/dev/null)" || id=""
      state=""
      if [ -n "$id" ]; then
        state="$(docker inspect --format '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}无健康探针{{end}}' "$id" 2>/dev/null)" || state=""
      fi
      case "$state" in
        'running healthy'|'running 无健康探针') echo "✅ $service ${state}。" ;;
        'running starting') echo "⚠️ $service 健康检查尚未完成。" ;;
        *)
          if [ "$service" = cloudflared ] && [ -z "$state" ]; then
            echo "⚠️ cloudflared 未创建（仅本地部署可跳过）。"
          else
            echo "❌ $service ${state:-未创建}。"
            result=1
          fi
          ;;
      esac
    done
    if compose_running new-api; then
      case "$(new_api_setup || true)" in
        true) echo "✅ New API 管理员已初始化。" ;;
        false) echo "❌ New API 管理员待初始化，请在本机打开 /setup。"; result=1 ;;
        *) echo "❌ New API 初始化状态不可用。"; result=1 ;;
      esac
    fi
    if compose_running muse2api; then
      muse_status || result=1
    fi
  else
    echo "❌ Docker 或 Compose 未就绪，跳过容器和本地接口检查。"
    result=1
  fi
  count=0
  if [ -d data/cliproxy-auth ]; then
    count="$(find data/cliproxy-auth -maxdepth 1 -type f -name '*.json' ! -name '.*' -print | wc -l | tr -d '[:space:]')"
  fi
  if [ "$count" -gt 0 ]; then
    echo "✅ CLIProxyAPI 凭据 JSON 文件 $count 个。"
  else
    echo "⚠️ CLIProxyAPI 凭据 JSON 文件 0 个。"
  fi
  base="$(read_env_value .env MUSE2API_PUBLIC_BASE)"
  base="${MUSE2API_PUBLIC_BASE-$base}"
  if [ -n "$base" ]; then
    public_probe "$base" || result=1
  else
    echo "⚠️ MUSE2API_PUBLIC_BASE 未配置，跳过公网探针。"
  fi
  return "$result"
}

setup_guide() {
  echo "1. 公网部署：配置域名、Cloudflare 和路由（README 第 1 步）。"
  echo "2. 设置 Mac 防休眠和断电自启（README 第 2 步）。"
  if ! docker info >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    echo "3. 下一步：安装并启动 Docker 引擎，然后运行 ./start.sh --all。"
    return
  fi
  if ! compose_running new-api; then
    echo "3. Docker 已就绪。下一步：运行 ./start.sh --all 启动本地服务。"
    return
  fi
  echo "4. 在浏览器完成所需的上游 OAuth（README 第 4 步）。"
  if [ "$(new_api_setup || true)" != true ]; then
    echo "5. 管理员待确认：在本机打开 New API 的 /setup，完成后台设置。"
  else
    echo "5. 管理员已初始化：确认渠道与下游 Key，公网部署运行 ./start.sh --tunnel。"
  fi
  echo "    最后运行 ./start.sh --doctor。"
}
