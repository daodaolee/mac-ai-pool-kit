# New API 一键全拉起交付包（Apple Silicon Mac 专属版）

## 0. 客户机已有 Claude Code？下载 ZIP，一句指令开启自动部署（推荐）

在本仓库点 **Code → Download ZIP**，解压后在终端用 `cd` 进入包含 `CLAUDE.md` 的目录，运行 `claude`，粘贴这一句：

```text
请按当前目录 CLAUDE.md 的四步流程部署 New API，执行可自动完成的预检、启动和验证。需要 sudo、浏览器登录或填写凭证时，请告诉我在本机怎么做，并汇报服务状态与剩余人工步骤。
```

本交付包专为 **Mac（含全新裸机 M4/M5/M6 Apple Silicon）** 设计，基于 Docker Compose 一键编排以下 4 个容器服务，**所有运行时与数据均隔离在当前目录 `./data/` 下**：

| 服务 | 容器名 | 本机端口 | 容器内网地址（New API 填这个） | 作用 |
| --- | --- | --- | --- | --- |
| **New API** | `new-api` | `23000` | `http://new-api:3000` | 统一 API 网关、渠道聚合、令牌分发、额度与白名单管控 |
| **CLIProxyAPI** | `cliproxyapi` | `23003` | `http://cliproxyapi:8317` | 将 Claude / ChatGPT(Codex) 订阅号转成标准 API 接口 |
| **muse2api** | `muse2api` | `23002` | `http://muse2api:23002` | 将 `muse.ai` 网页免费额度转成生图 / 生视频 / 对话 API（内置无头 Chromium + ffmpeg） |
| **Cloudflare Tunnel** | `new-api-cloudflared` | 无（出站隧道） | 指向 `http://new-api:3000` | 免公网 IP、免备案，为 New API 绑定自定义 HTTPS 域名 |

> **零宿主机环境依赖**：除安装一个 **OrbStack（Docker 引擎）** 外，Mac 宿主机**无需安装** Homebrew、Python、Go、Node.js、Chrome 或 ffmpeg。

---

## 1. 准备工作（Mac 裸机环境预检 + 防休眠 + OrbStack + Cloudflare 隧道）

### 1.1 设置 Mac 防休眠与断电自动开机（7×24 运行必做）
在 Mac 终端执行（输入开机密码确认）：

```bash
# 插电状态下永不休眠、不关闭硬盘、不断网，断电恢复后自动开机
sudo pmset -c sleep 0 disksleep 0 powernap 0 autorestart 1 womp 1
```

（可选）系统设置核对：**系统设置 → 能源** → 开启「显示器关闭时防止自动进入睡眠」与「断电后自动启动」。

### 1.2 安装 OrbStack 并开启开机自启（唯一需要装的软件）
- **方式 A（推荐，裸机最省心，无需 Homebrew）**：浏览器打开 [https://orbstack.dev](https://orbstack.dev)，下载 `.dmg` 安装包，拖入 **应用程序（Applications）**，双击打开一次完成初始化。
- **方式 B（若本机已有 Homebrew）**：
  ```bash
  brew install --cask orbstack && open -a OrbStack
  ```
- **设置开机自启**：打开 OrbStack → 右上角 **Settings（设置）→ System** → 勾选 **Start at login（登录时启动）**。
- **验证就绪**：终端执行 `docker --version`，有版本号输出即可（`start.sh` 也会在启动前自动检查并在未启动时自动拉起 OrbStack）。

### 1.3 创建 Cloudflare Tunnel 获取 Token（如需公网 HTTPS 域名访问）
> 若暂时只需本机 / 局域网测试，可跳过本小节，先执行第 2 步，后续随时补填 Token 重跑 `./start.sh --all`。

1. 登录 [Cloudflare Zero Trust](https://one.dash.cloudflare.com/) → 左侧 **Networks → Tunnels** → 点击 **Create a tunnel** → 选择 **Cloudflared**。
2. 给隧道起名（如 `mac-new-api`）并保存。
3. 在安装命令页面复制 `--token` 后面的长字符串（以 `eyJ...` 开头），备用。
4. 切换到 **Public Hostname（公共主机名）** 标签页，添加一条路由：
   - **Subdomain / Domain**：填你的对外域名（如 `api.yourdomain.com`）
   - **Service Type**：`HTTP`
   - **URL**：`new-api:3000`（直接填写容器名与容器内端口）

---

## 2. 拷贝交付包并一键启动

1. 将本交付包解压到 Mac 固定目录（例如 `~/new-api-kit/`），进入该目录：
   ```bash
   cd ~/new-api-kit
   ```
2. （可选）如果已在 1.3 拿到 Cloudflare Tunnel Token，先生成 `.env` 并填入 `TUNNEL_TOKEN=`：
   ```bash
   [ -e .env ] || (umask 077; cp -n .env.example .env)
   open -e .env   # 找到 TUNNEL_TOKEN= 粘贴 Token 后保存关闭
   ```
3. 执行**一键全拉起**：
   ```bash
   ./start.sh --all
   ```

**脚本首次运行会自动完成以下动作（全自动，无需手配）**：
- 检查 Docker / OrbStack 状态（若未启动自动拉起并等待就绪）。
- 预创建 `./data/new-api`、`./data/cliproxy-auth`、`./data/muse2api` 数据目录。
- 自动生成 `.env` 并随机生成高强度 `MUSE2API_API_KEY`（`m2a_...`）。
- 自动生成 `cliproxy/config.yaml` 并随机生成高强度 `CLIProxyAPI` 密钥（`sk-cliproxy-...`）。
- 自动构建 `muse2api` 镜像（首次约 1–3 分钟，后续秒开）并启动所有容器。
- 若 `.env` 中 `TUNNEL_TOKEN` 暂为空，脚本会自动先拉起前 3 个本地服务；待填好 Token 后再运行一次 `./start.sh --all` 即可自动补起隧道。

常用运维命令：
```bash
./start.sh --status          # 查看所有容器状态与健康检查
./start.sh --keys            # 随时查看自动生成的 CLIProxyAPI 与 muse2api 密钥
./start.sh --logs            # 查看全部服务实时日志（也可 ./start.sh --logs muse2api）
./start.sh --stop            # 停止并移除容器（./data 内所有数据安全保留）
```

---

## 3. 授权号源（CLIProxyAPI + muse2api）

### 3.1 CLIProxyAPI 授权 Claude / Codex 订阅号
直接在交付包目录运行对应的一键登录命令：

- **登录 Claude 订阅号**：
  ```bash
  ./start.sh --claude-login
  ```
  复制终端打印的 `https://claude.ai/oauth/authorize?...` 链接到 Mac 浏览器打开并完成授权，回调地址 `http://localhost:54545/callback` 会自动穿透进容器并把凭证保存到 `./data/cliproxy-auth/`。

- **登录 ChatGPT / Codex 订阅号**：
  ```bash
  ./start.sh --codex-login
  ```
  复制终端打印的授权链接到 Mac 浏览器登录，自动回调 `http://localhost:1455/auth/callback` 完成绑定。
  （若在纯远程 SSH 环境下不方便走本地回调，可改用设备码登录：`./start.sh --codex-device-login`）

> 如需接入多个 Claude / Codex 账号轮询，重复执行上述命令登录不同账号即可，凭证会自动保存在 `./data/cliproxy-auth/` 并热加载生效。

### 3.2 muse2api 导入 Cookie（免费增强渠道）
1. 先查看自动生成的 `muse2api` 管理密码（即 `MUSE2API_API_KEY`）：
   ```bash
   ./start.sh --keys
   ```
2. 浏览器打开 `http://localhost:23002`，输入上一步的 `m2a_...` 密钥进入管理后台。
3. 在「账号管理」页面，按页面引导使用浏览器插件（位于 `muse2api-src/extension/`）或粘贴 `muse.ai` 登录后的 Cookie（`hatch_sess`）导入 1 个或多个免费账号，确认状态显示「可用 / 在线」。

> **定位提示**：`muse2api` 依赖无头 Chromium 维持网页登录态，适合作为**免费增强渠道**（`muse-spark` / `muse-image` / `muse-video`）；主力生产对话建议同时在 New API 接入 CLIProxyAPI（Claude/Codex）或官方 API Key（如 DeepSeek / OpenAI / Anthropic）兜底。

---

## 4. New API 后台初始化、接入渠道与分发 Key

### 4.1 初始化 New API 管理员
1. 浏览器打开 `http://localhost:23000`（或已绑定的 `https://api.yourdomain.com`）。
2. 首次访问自动进入初始化向导（`/setup`），设置 **Root 管理员用户名**（≤12 字符）与**强密码**并登录。

### 4.2 读取本机自动生成的内网对接密钥
在终端执行：
```bash
./start.sh --keys
```
（或手动查看：`grep '^MUSE2API_API_KEY=' .env` 与 `cat cliproxy/config.yaml`）

### 4.3 在 New API 添加上游渠道（使用容器内网地址直连）
进入 New API 后台 **「渠道」→「添加渠道」**：

1. **接入 CLIProxyAPI（Claude / Codex 订阅号池）**
   - **渠道类型**：`OpenAI`（或按需另建一条 `Anthropic` 类型渠道对接原生 Claude 协议）
   - **代理 / Base URL**：`http://cliproxyapi:8317`
   - **密钥（API Key）**：填入 `./start.sh --keys` 输出的 `sk-cliproxy-...`
   - **模型**：点击「获取模型列表」或手工勾选已授权的 Claude / Codex 模型，点「测试」通过后保存。

2. **接入 muse2api（免费对话 / 生图 / 生视频）**
   - **渠道类型**：`OpenAI`
   - **代理 / Base URL**：`http://muse2api:23002`
   - **密钥（API Key）**：填入 `./start.sh --keys` 输出的 `m2a_...`
   - **模型**：填写 `muse-spark,muse-image,muse-video`
   - 点击「测试」确认连通后保存。

3. **（可选）接入官方 API 兜底渠道**
   - 例如 DeepSeek / OpenAI / OpenRouter 等，直接在「渠道」添加对应官方 Key 并绑定到目标分组即可。

### 4.4 规划分组并签发下游分发 Key（Token）
1. 进入 **「令牌」→「添加令牌」**。
2. 填写名称（如 `研发团队-生产`）、选择所属分组、按需设置 **额度上限** 与 **过期时间**。
3. 开启 **「模型限制（白名单）」**，仅勾选允许该令牌调用的模型，防止误用高价模型。
4. 复制生成的 `sk-...` 分发给客户端（Cursor / OpenCode / Cherry Studio / Claude Code 等），客户端配置：
   - **Base URL**：`https://api.yourdomain.com/v1`（本机测试填 `http://localhost:23000/v1`）
   - **API Key**：刚签发的 `sk-...`

---

## 交付自检 TODO Checklist

- [ ] **第 1 步**：Mac 已执行 `pmset` 防休眠与断电自启；OrbStack 已安装并勾选「登录时启动」
- [ ] **第 1 步**：（如需公网）Cloudflare Tunnel 已创建，Public Hostname 指向 `HTTP` -> `new-api:3000`，Token 已写入 `.env`
- [ ] **第 2 步**：已执行 `./start.sh --all`，且 `./start.sh --status` 显示所有目标容器均为 `Up` / `healthy`
- [ ] **第 3 步**：已运行 `./start.sh --claude-login` / `./start.sh --codex-login` 完成订阅号授权（凭证落盘至 `./data/cliproxy-auth/`）
- [ ] **第 3 步**：（如启用 Muse）已访问 `http://localhost:23002` 导入至少 1 个 `muse.ai` 账号 Cookie
- [ ] **第 4 步**：已访问 `http://localhost:23000` 完成 Root 管理员初始化并妥善保存密码
- [ ] **第 4 步**：已在 New API 后台添加 `http://cliproxyapi:8317` 与 `http://muse2api:23002` 渠道并「测试」通过
- [ ] **第 4 步**：已创建带模型白名单的分发令牌 `sk-...`，并在客户端实测对话/生图成功
- [ ] **备份建议**：定期备份整个 `./data/` 目录（及 `.env`、`cliproxy/config.yaml`），换机迁移直接拷贝即可恢复

## 上游项目致谢

- [QuantumNous/new-api](https://github.com/QuantumNous/new-api)
- [router-for-me/CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)
- [czg86389-hub/muse2api](https://github.com/czg86389-hub/muse2api)
- [cloudflare/cloudflared](https://github.com/cloudflare/cloudflared)
