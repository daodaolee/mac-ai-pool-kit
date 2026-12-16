# 在 M6 上部署 New API

本仓库是 Apple Silicon Mac 的 Docker Compose 交付包。部署入口是 `./start.sh --all`，手工操作见 [README.md](README.md)。

| Compose 服务 | 默认本机端口 | 容器内网地址 |
| --- | --- | --- |
| `new-api` | `23000` | `http://new-api:3000` |
| `muse2api` | `23002` | `http://muse2api:23002` |
| `cliproxyapi` | `23003` | `http://cliproxyapi:8317` |
| `cloudflared` | 无，出站隧道 | 转发至 `http://new-api:3000` |

- 仅在本交付目录操作。严禁删除或覆盖 `./data/` 内的任何内容，严禁修改 Compose 服务、网络、挂载或其他交付包核心架构。
- 需要 `sudo`、浏览器 OAuth 或 Cookie 登录时，暂停该操作并明确告诉客户如何在本机完成。
- 保留现有 `.env` 和 `cliproxy/config.yaml`。凭证留在本机，禁止把 Token、Cookie 和 Key 带入对话、工具输出、Git 或交付报告。脚本的启动和状态输出也包含 Key，采集输出时按下述步骤处理。

## 1. 非交互预检

在仓库根目录运行 `pmset -g`、`docker --version`，并用 `command -v brew` 检测 Homebrew。用 `docker info` 验证引擎在线，再用 `docker compose version` 检查 Compose。若引擎未运行且已安装 OrbStack，执行 `open -a OrbStack`，等待就绪后复查。Docker 命令不在 PATH 时，可检查 `~/.orbstack/bin`、`/Applications/OrbStack.app/Contents/MacOS/xbin` 和 `/opt/homebrew/bin`。如需安装 OrbStack 或完成首次初始化，提示客户按 README §1.2 操作。把需要调整的电源设置列入第 4 步。

## 2. 配置并启动

- 如需公网访问，确认已准备 Cloudflare Tunnel 与公网主机名。若 `.env` 不存在，在仓库根目录执行 `[ -e .env ] || (umask 077; cp -n .env.example .env)`。请客户在本机编辑器中填写或确认 `TUNNEL_TOKEN=`，只检查字段是否非空，避免读取或打印其内容。已有 Token 时直接保留。
- 在仓库根目录执行 `./start.sh --all >/dev/null`，检查退出码。Token 为空时脚本只启动前三个服务。若客户需要公网，等客户填好 Token 后重跑。首次部署使用公网时，先在本机完成 New API 管理员初始化，再开放 Cloudflare 公共主机名。

## 3. 验证状态和内网 Key

先用以下命令查看容器状态，并让两把内网 Key 只在客户本机的交互终端中显示。命令示例以默认端口为准。自定义端口时，用实际的 `NEW_API_PORT` 替换。

```bash
set -o pipefail
./start.sh --status | sed '/^================ 当前自动生成/,$d'
curl -fsS --max-time 15 http://localhost:23000/api/status | grep -E '"success"[[:space:]]*:[[:space:]]*true' >/dev/null
./start.sh --keys | awk '
  /CLIProxyAPI API Key/ && $0 ~ /:[[:space:]]*[^<[:space:]]/ { proxy = 1 }
  /muse2api API Key/ && $0 ~ /:[[:space:]]*[^<[:space:]]/ { muse = 1 }
  END {
    print "CLIProxyAPI Key " (proxy ? "已就绪" : "待初始化")
    print "muse2api Key " (muse ? "已就绪" : "待初始化")
    exit !(proxy && muse)
  }'
```

等待健康检查后重试暂未就绪的本地探针。公网主机名生效后，将下列命令中的 `<公网主机名>` 替换为客户的实际主机名，再验证 HTTPS 和响应中的 `success: true`。无隧道或主机名时记录公网验证待办。

```bash
curl -fsS --max-time 15 'https://<公网主机名>/api/status' | grep -E '"success"[[:space:]]*:[[:space:]]*true' >/dev/null
```

## 4. 交给客户的操作

- 按 README §1.1 在本机终端执行所需的 `sudo pmset`，并在 OrbStack 的 Settings → System 启用 Start at login。
- 如需 Claude 或 Codex 渠道，在本机分别运行 `./start.sh --claude-login` 和 `./start.sh --codex-login`，在浏览器完成授权。
- 如需 Muse 渠道，在本机终端运行 `./start.sh --keys` 查看 Key，打开 `http://localhost:23002`，并按页面引导导入自己的 `muse.ai` Cookie。
- 打开 `http://localhost:23000` 初始化并登录 New API。使用上表的容器内网地址和本机终端显示的 Key 添加渠道，测试通过后按需签发下游 Key。
- 若需公网访问，完成管理员初始化后启用公共主机名，回到第 3 步核验公网状态。汇报各服务状态、本地与公网探针结果，以及剩余人工操作。
