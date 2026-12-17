# New API 客户部署包

## 0. 交给任意 AI（Claude Code / Codex / OpenCode / Cursor）自动安装

在 GitHub 选择 **Code → Download ZIP**，解压到 Apple Silicon Mac 的固定目录。进入包含 `AGENTS.md` 的目录，启动你使用的 AI 编码工具（如 `claude`、`codex`、`opencode` 或在 Cursor 中打开该目录），粘贴下面这段：

> 请按当前目录 AGENTS.md 的流程部署本交付包。先运行 ./start.sh --setup-guide 和 --doctor，按 README 的顺序提示我完成各项人工操作。用 ./start.sh --all 启动本地服务，确认我已在本机初始化管理员后再启用 Cloudflare Tunnel。只汇报状态，凭证由我在本机处理。

也可以手动执行。Docker 就绪后运行 `./start.sh --all`，在本机完成第 4、5 步，然后按需运行 `./start.sh --tunnel` 和 `./start.sh --doctor`。

脚本会创建数据目录和缺失的本地配置，生成随机渠道密钥，构建 Muse 服务，启动所需容器并检测公网上线条件。宿主机运行容器只需 Docker 和 Compose。

## 人工操作清单

- [ ] **1. 域名与 Cloudflare**。需要公网时，购买域名、验证邮箱、切换名称服务器，创建隧道并配置路由。
- [ ] **2. Mac 电源**。在本机输入管理员密码，设置插电防休眠和支持机型的断电自启。
- [ ] **3. 容器引擎**。安装并首次启动 OrbStack、Docker Desktop 或 Colima，配置随登录恢复。
- [ ] **4. 上游授权**。本地服务启动后，在浏览器完成所需 OAuth。使用 Muse 原生服务时，在自己的浏览器中登录对应账号。
- [ ] **5. New API 后台**。在本机完成 `/setup`，添加渠道并签发限权 Key。配置公网的客户在这一步完成后启动隧道。

## 1. 域名和 Cloudflare

### Spaceship

可选择 Spaceship，结账前核对首年与续费价格、注册局验证要求。Spaceship 支持支付宝，结账时核对可用选项。 [Spaceship 支付说明](https://www.spaceship.com/blog/technology/)`.de` 的价格及费用以报价为准。注册域名和使用 Cloudflare Tunnel 本身不构成免实名或免备案承诺。 [Spaceship 域名](https://www.spaceship.com/domains/) · [DENIC 验证说明](https://www.denic.de/fileadmin/Grafiken_Bilder/NIS-2/Questions_and_Answers_About_NIS-2_Verifications_en.pdf)

1. 若希望手动续费，关闭 **Auto-renewal** 避免自动扣费，给到期日设提醒。
2. 打开验证邮件，点击验证链接，避免域名因资料未验证被暂停解析。
3. 如果旧 DNS 已启用 DNSSEC，先停用并移除旧 DS，等待注册局更新。更换签名服务器时残留 DS 会导致验证失败，`.de` 还可能卡在 DENIC 预检。Cloudflare 激活后可按新 DS 重新启用。 [DENIC 预检](https://nast.denic.de/docs/spec/spec_en.pdf)
4. 在 Cloudflare 用 **Onboard a domain** 添加现有域名，选 Free。先盘点并保留邮件等现有 DNS 记录，再到 Spaceship **Custom Nameservers** 填入 Cloudflare 分配的两个 NS。等待 Cloudflare 显示 Active 后配置隧道。

### 隧道和两条路由

在 **Zero Trust → Networks → Tunnels** 创建 Cloudflared 隧道。把 Token 写到本机 `.env` 的 `TUNNEL_TOKEN`，避免粘贴到聊天或命令行。若 Token 泄露，立即 **Rotate token**，勾选断开现有连接，替换本机 Token 后重新执行 `./start.sh --tunnel`。 [Cloudflare Token 轮换](https://developers.cloudflare.com/tunnel/reference/tunnel-tokens/)

采用 `c1.example.com` 这样的单级子域名。Free 全量接入的 Universal SSL 通常覆盖主域及一级子域，`api.c1.example.com` 需要额外证书覆盖。多个客户可共用一个主域，独立子域和隧道可以降低域名成本并便于管理。可按每 3–5 个客户拆一个主域，缩小改错或域名失效的影响范围。 [Cloudflare 证书覆盖](https://developers.cloudflare.com/ssl/edge-certificates/universal-ssl/limitations/)

在同一主机名下配置 **Published applications**，顺序如下。

| 顺序 | 主机名 | Path | Service |
| --- | --- | --- | --- |
| 1 | `c1.example.com` | `^/v1/media/.*` | `http://muse2api:23002` |
| 2 | `c1.example.com` | 留空 | `http://new-api:3000` |

- 规则从上往下首条命中。媒体规则必须排在全路径规则前。
- Path 使用 Go 正则。`^/v1/media/.*` 匹配前缀和其后任意字符。`/v1/media/*` 的星号只重复前一个斜杠。
- Cloudflared 在自己的容器内，服务地址使用 Compose 服务名及容器端口。`localhost` 会指向 Cloudflared 自身。
- 在 `.env` 填 `MUSE2API_PUBLIC_BASE=https://c1.example.com`。Muse 返回的生图媒体 URL 需要从外部也能访问。修改后运行 `./start.sh --all` 应用配置。

## 2. Mac 电源

在本机终端执行并输入管理员密码：

```bash
sudo pmset -c sleep 0 autorestart 1
```

`./start.sh --doctor` 读取 `pmset -g custom` 的插电配置。部分机型不提供 `autorestart`，可在「系统设置 → 能源」核对可用选项。应用通常在登录后自启，断电恢复时应分别验证 Mac 启动、用户登录和 Docker 恢复。

## 3. OrbStack、Docker Desktop 或 Colima

| 引擎 | 选择依据 |
| --- | --- |
| OrbStack | 图形界面简便。从官网安装并打开一次，在 Settings → System 启用 Start at login。个人非商业用途按免费条款使用。商业评估期限为 30 天，接单部署需有效许可证。 |
| Docker Desktop | 安装后打开一次，设置随登录启动。小企业同时满足少于 250 名员工且年收入低于 1,000 万美元时可免费商用。 |
| Colima | MIT 开源。已有 Homebrew 时可安装 `colima docker docker-compose`，按安装提示配置 Compose 插件，再运行 `colima start`。需要无人值守时配置并验证登录后启动。 |

[OrbStack 条款](https://docs.orbstack.dev/legal/terms) · [Docker Desktop 许可](https://docs.docker.com/subscription/desktop-license/) · [Colima 项目](https://github.com/abiosoft/colima)

运行 `docker compose version` 确认插件可用，再运行 `./start.sh --all`。同机部署多个客户时使用不同的 Compose 项目名、宿主机端口与各自数据目录。默认本机端口仅绑定 IPv4 回环。已有安装从旧版升级时，Compose 可能重建容器，数据仍由交付目录的绑定挂载提供。

## 4. 上游授权与 Muse

- **Claude / Codex OAuth**：在本机运行 `./start.sh --claude-login` 或 `./start.sh --codex-login`，按终端提示在浏览器完成授权。Codex 回调不可用时可用 `./start.sh --codex-device-login`。
- **Gemini（Antigravity / Google AI Ultra）OAuth**：
  - 运行 `./start.sh --antigravity-login`，按终端提示在浏览器完成授权，接入 Antigravity 账号里的 Gemini / Claude 额度（复用本地回调端口 `54545`）。
  - 运行 `./start.sh --google-ultra-login`，接入 Google AI Ultra 订阅号（复用本地回调端口 `54545`；CLIProxyAPI 默认关闭此 provider，需先在 `cliproxy/config.yaml` 中补齐 `oauth.providers.google-ultra.client-id`、`client-secret`、`client-version` 后启用）。
  - 若使用普通 Google AI Studio API Key（`AIza...`），无需经过 CLIProxyAPI，可直接在 New API 后台「渠道 → 添加渠道」选择「Google Gemini」渠道直连。
- 为实际使用的渠道确认上游支持该接入方式。
- **Muse 多账号无痕隔离一键抓号**：在本机运行 `./start.sh --muse-login acc-01`（多号依次运行 `acc-02`、`acc-03`）。脚本会用全新独立临时 `--user-data-dir` 启动隔离的 Chrome 窗口（不影响日常浏览器、不串号），登录成功抓到 `hatch_sess` 后自动入库并关闭临时窗口。**切勿在网页内点击「退出登录 / Sign Out」**，否则服务端会立即吊销该 Cookie 导致失效。需要稳定生图 API 时，可在 New API 添加上游正式提供的图像 API。
- 对于已有服务配置，`./start.sh --muse-status` 可读取本机 Muse 的已启用账号数与浏览器进程状态。单个账号是否仍可用，要以实际生成请求为准。

## 5. 初始化管理员、添加渠道与发 Key

1. 从本机打开 `http://localhost:23000/setup`，设置独立强密码并登录。即使已填 Tunnel Token，脚本也要求本地 `/api/status` 返回 `data.setup: true` 才启动隧道。公网部署完成初始化后运行 `./start.sh --tunnel`。
2. 在后台「渠道 → 添加渠道」，使用本机交互终端里 `./start.sh --keys` 显示的对应密钥。Compose 服务间使用内网 DNS 直连。

   | 渠道 | Base URL | 模型 |
   | --- | --- | --- |
   | CLIProxyAPI | `http://cliproxyapi:8317` | 从已授权上游获取（Claude / Codex / Antigravity / Google AI Ultra） |
   | 已配置的 muse2api | `http://muse2api:23002` | `muse-spark`、`muse-image`、`muse-video` |
   | 官方 API（含 Google AI Studio） | 上游提供的 API 地址（Google AI Studio `AIza...` 选「Google Gemini」渠道直连） | 按上游文档与模型列表设置 |

3. 测试渠道后，在「令牌」中按客户发放 Key，设置额度、有效期和模型白名单。客户端使用这里签发的下游 Key。

## 客户端接入

OpenAI 兼容客户端公网 Base URL 为 `https://c1.example.com/v1`。安装在同一台 Mac 上的客户端可用 `http://127.0.0.1:23000/v1` 直连，省去外部 DNS 和隧道路程。

### OpenCode

安装 `brew install opencode`。OpenCode 适合在本地项目中读写文件、调用工具和编写代码。Muse 原生网页用于对话与媒体生成。新版 Homebrew 安装通常为 OpenCode V2。用 `opencode --version` 确认版本。V1 的 `~/.config/opencode/opencode.json` 示例。把 `your-model-id` 换成 New API 令牌实际允许的模型 ID，并在启动 OpenCode 前通过本机安全方式将签发的 Key 加载到 `NEW_API_KEY`。 [OpenCode 配置](https://opencode.ai/v1/docs/config/) · [OpenCode 软件包](https://formulae.brew.sh/formula/opencode)

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "new-api": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "New API",
      "options": {
        "baseURL": "http://127.0.0.1:23000/v1",
        "apiKey": "{env:NEW_API_KEY}"
      },
      "models": {
        "your-model-id": { "name": "Your model" }
      }
    }
  },
  "model": "new-api/your-model-id"
}
```

V2 使用下列同等配置。模型 ID 仍须与 New API 一致。 [OpenCode V2 供应商配置](https://opencode.ai/docs/providers/)

```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "new-api": {
      "package": "@opencode/ai/providers/openai-compatible",
      "name": "New API",
      "env": ["NEW_API_KEY"],
      "settings": { "baseURL": "http://127.0.0.1:23000/v1" },
      "models": { "your-model-id": { "name": "Your model" } }
    }
  },
  "model": "new-api/your-model-id"
}
```

### Cherry Studio、Claude Code、Cursor

- **Cherry Studio**：添加 OpenAI 兼容供应商，按界面填入网关与下游 Key。添加绘画模型后验证 `/v1/images/generations`，对话使用独立的聊天模型。不同版本可能自动补上 `/v1`，始终检查最终请求地址。
- **Claude Code**：设置 `ANTHROPIC_BASE_URL` 为网关根地址 `https://c1.example.com` 或本机 `http://127.0.0.1:23000`，Claude Code 会追加 `/v1/messages`。使用 `ANTHROPIC_AUTH_TOKEN` 加载下游 Key，并选用 New API 中验证过的 Anthropic 协议渠道及模型。 [Claude Code 网关配置](https://code.claude.com/docs/en/llm-gateway)
- **Cursor**：若版本和功能支持自带 OpenAI Key，在 Settings → Models → API Keys 设置 **Override OpenAI Base URL**，使用公网 `/v1` 地址。若当前版本从 Cursor 服务端发起请求，该服务无法访问 Mac 的回环地址。 [Cursor API Keys](https://cursor.com/docs/settings/api-keys)

## 验收和运维

```bash
./start.sh --setup-guide
./start.sh --doctor
./start.sh --status
./start.sh --logs muse2api
```

全链路验收应至少发起一次对话及启用时的一次生图。公网探针预期 `/api/status` 返回 200，媒体探针返回 404 JSON「文件不存在」。媒体探针为 HTML、其他 JSON 或非预期状态时，检查协议、转发地址和媒体规则顺序。

`./start.sh --help` 查看可用命令。`--stop` 停止本交付项目的容器，数据留在本机。备份 `data/`、`.env` 和 `cliproxy/config.yaml` 时用加密存储，交付包只包含模板与源码。
