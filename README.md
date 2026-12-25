# Feishu Personal Agent（Hermes Agent + 飞书长连接 + Vertex AI Gemini）

一套可直接在 Google Cloud Compute Engine（Always Free `e2-micro`）上从零复现的 24 小时个人 AI 助手部署模板，基于 **Nous Research Hermes Agent**、**飞书官方 WebSocket 长连接插件** 与 **Vertex AI (Gemini) 免密钥 ADC**，采用**前后脑双脑架构**实现轻聊秒回、重活隔离执行、单窗口长期续聊。

---

## 架构概览

```text
飞书 App ⇄ (WebSocket 长连接，无需公网域名/入站端口)
           └── hermes-gateway.service (systemd 常驻，GCP e2-micro Ubuntu 24.04)
                 ├── 前脑（主对话）：Vertex AI google/gemini-3.8-flash (low)
                 │     └── 容灾回退：gemini-3-flash-preview → gemini-4-hydrogen
                 ├── 后脑（delegate_task 隔离执行）：Vertex AI google/gemini-helium (medium)
                 │     └── 容灾回退：gemini-4-hydrogen (medium) → gemini-3.1-pro-preview (medium)
                 └── 静默后台辅助：compression / title_generation / background_review (3.8-flash)
```

### 核心特性
- **低成本免费层运行**：适配 GCP 美区 Always Free（`us-west1` / `us-central1` `e2-micro` + 30GB `pd-standard` + `STANDARD` 网络层 + 2GB Swap）。
- **零静态云密钥**：VM 绑定最小权限 Service Account（仅授予 `roles/aiplatform.user`），通过 GCE 原生元数据 ADC 免 Key 调用 Vertex AI。
- **网络与权限安全**：UFW 仅放行 SSH（`22/tcp`），飞书采用主动出站 WebSocket 长连接；凭证文件 `~/.hermes/.env` 权限 `600`，锁定单用户白名单（`FEISHU_ALLOWED_USERS`）。
- **清爽对话体验**：支持免审批命令执行（`approvals.mode: off`）以及关闭后台复盘、模型回退与过程弹窗通知，保持飞书对话界面干净。

---

## 目录结构

| 文件 | 用途 |
| --- | --- |
| `SOUL.md` | 前后脑协作提示词模板，个人背景和偏好仅在服务器上填写 |
| `config/hermes-overrides.yaml` | Hermes `~/.hermes/config.yaml` 关键配置参考（Vertex AI、前后脑路由、免审批、静默通知） |
| `.env.example` | 飞书长连接与白名单环境变量模板（切勿提交真实 `.env`） |
| `systemd/hermes-gateway.service` | Linux 系统级 `systemd` 常驻服务配置参考 |
| `scripts/setup_gcp_vm.sh` | 一键创建 GCP Always Free VM 与最小权限 Service Account 的脚本 |

---

## 快速复现步骤

### 1. 创建 GCP Always Free VM 与最小权限 SA
本机安装并登录 `gcloud` 后执行：
```bash
export GCP_PROJECT="<YOUR_GCP_PROJECT_ID>"
bash scripts/setup_gcp_vm.sh
```

### 2. 登录服务器配置 2GB Swap、UFW 与时区
```bash
gcloud compute ssh --tunnel-through-iap hermes-bot --zone=us-west1-b --project="$GCP_PROJECT"

# 在 VM 内执行：
sudo timedatectl set-timezone Asia/Shanghai
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
echo 'vm.swappiness=20' | sudo tee /etc/sysctl.d/99-swap.conf && sudo sysctl -w vm.swappiness=20

sudo ufw default deny incoming && sudo ufw default allow outgoing && sudo ufw allow 22/tcp && sudo ufw --force enable
```

### 3. 安装 Hermes Agent 与官方飞书插件
```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh -o /tmp/install_hermes.sh
bash /tmp/install_hermes.sh --non-interactive --skip-browser --skip-computer-use
source ~/.bashrc

hermes plugins install feishu
hermes plugins enable feishu
```

首次部署时，在服务器上参考 `config/hermes-overrides.yaml` 配置 `~/.hermes/config.yaml`，填写实际项目 ID。若 `~/.hermes/SOUL.md` 尚不存在，可用仓库中的 `SOUL.md` 初始化，再在服务器上填写个人背景和偏好。已有配置请保留。

### 4. 配置飞书开放平台（长连接模式）
1. 在 [飞书开放平台](https://open.feishu.cn/app) 的**企业/团队组织**下创建企业自建应用（注意：个人非企业租户可能触发 `21001` 权限拦截）。
2. 开启 **机器人** 能力，在 **权限管理** 开通 `im:message`、`im:message:send_as_bot`、`im:resource`、`im:chat`、`im:chat:readonly`、`contact:user.id:readonly`、`admin:app.info:readonly`。
3. 参考 `.env.example` 将 `FEISHU_APP_ID` 与 `FEISHU_APP_SECRET` 写入服务器 `~/.hermes/.env`（`chmod 600`），并安装启动 `systemd` 常驻服务：
   ```bash
   sudo env "PATH=$HOME/.local/bin:$PATH" "HERMES_HOME=$HOME/.hermes" \
     "$HOME/.local/bin/hermes" gateway install --system --run-as-user "$USER" --start-on-login --start-now
   ```
4. 待日志确认长连接上线后，回到飞书后台 **事件与回调 → 事件配置**，选择 **使用长连接接收事件** 并订阅 `im.message.receive_v1`，发布版本生效。
5. 给机器人发第一条私聊消息，按提示执行 `hermes pairing approve feishu <配对码>`，并将自己的 `open_id` 写入 `FEISHU_ALLOWED_USERS` 锁死单用户白名单。

---

## 维护已有部署

1. 通过上面的 `gcloud compute ssh` 命令登录，直接修改服务器上的文件。保留已有个人设置，不要用仓库模板覆盖线上文件。
2. 按需重启网关，检查服务状态和飞书连接。确认生效后，只把可复用的改动整理到本地模板。仅涉及个人信息的改动留在线上。
3. 用占位符替换真实标识和凭证。不要把原始配置、聊天记录、日志或备份下载到仓库。提交前用 `git diff --cached` 检查拟提交内容，并确认 Git 作者和提交者使用可公开的邮箱，再提交并推送到 GitHub。

## 常用运维命令

```bash
sudo systemctl status hermes-gateway.service     # 查看服务状态
sudo systemctl restart hermes-gateway.service    # 修改配置后重启（e2-micro 预热约 20~40s）
cat ~/.hermes/gateway_state.json                 # 检查飞书连接状态 (connected)
sudo journalctl -u hermes-gateway -f             # 实时查看 systemd 日志
tail -f ~/.hermes/logs/gateway.log               # 实时查看网关与飞书收发日志
hermes cron list                                 # 查看定时任务
```
