# 部署 New API 客户交付包

只在当前客户交付目录操作。保留现有数据、配置和密钥。不要读取或回显凭证值到聊天、日志或 Git。凭证由客户在本机编辑器或交互终端操作。

## 自动执行

1. 运行 `./start.sh --setup-guide` 和 `./start.sh --doctor`。首次部署出现文件或容器缺失属于待安装状态。按 README 的顺序提示客户完成需要人工参与的动作。
2. Docker 引擎与 Compose 就绪后，运行 `./start.sh --all`。脚本生成缺失的配置和密钥并启动三个本地服务。只有本机 `/api/status` 明确返回 `data.setup: true` 且配置了 Token 才打开隧道。常规部署使用该保护。
3. 公网部署时，等客户完成本机管理员初始化并填妥 `TUNNEL_TOKEN` 与 `MUSE2API_PUBLIC_BASE`，再运行 `./start.sh --tunnel`。两条 Cloudflare 路由必须使用相同主机名，媒体规则在前。
4. 运行 `./start.sh --doctor`、`./start.sh --status`。如需核对既有 Muse，运行 `./start.sh --muse-status`，已启用数只代表服务配置。公网媒体探针命中 Muse 的标志是 404 JSON「文件不存在」。在本机让客户用自己签发的 Key 完成对话、生图实测。
5. 汇报已完成的步骤、服务与路由状态，以及待客户实测的部分。 `./start.sh --help` 可查看命令列表。

## 人工参与顺序

1. **域名和 Cloudflare**。客户购买和验证域名、改 NS、创建隧道、配置 Published applications。Order 1 为 `^/v1/media/.*` → `http://muse2api:23002`。Order 2 路径留空，转发至 `http://new-api:3000`。
2. **Mac 电源**。客户在本机运行 README 中的 `sudo pmset` 并输入密码。
3. **Docker 引擎**。客户安装、首次打开并设置登录时启动，自动流程随后启动本地服务。
4. **上游授权**。由客户在浏览器完成 OAuth：`--claude-login`、`--codex-login`（或 `--codex-device-login`），以及 Gemini 方向的 `--antigravity-login`（Antigravity Gemini / Claude 额度）和 `--google-ultra-login`（Google AI Ultra，需先在 `cliproxy/config.yaml` 配置 `oauth.providers.google-ultra` 后启用）；普通 Google AI Studio `AIza...` API Key 不经 CLIProxyAPI，直接在 New API 后台「Google Gemini」渠道直连。需要接入多账号 Muse 时，可提示客户在本机运行 `./start.sh --muse-login acc-01`（多号依次换标签运行），登录成功会自动关闭独立隔离窗口，切勿在网页里点击退出登录。
5. **New API 后台**。客户打开 `http://localhost:23000/setup` 初始化管理员。渠道容器内网地址对应：`http://cliproxyapi:8317`（承接全部 CLIProxyAPI OAuth 号源，含 Claude / Codex / Antigravity / Google AI Ultra）与 `http://muse2api:23002`（Muse）；普通 Google AI Studio Key 走「Google Gemini」官方渠道直连。客户通过本机终端的 `./start.sh --keys` 取内网渠道密钥，随后测试渠道并签发下游 Key。公网客户端用 HTTPS，Mac 上的 OpenAI 兼容客户端用 `http://127.0.0.1:23000/v1` 直连。
