#!/usr/bin/env bash
# 将本地 SOUL.md 同步到远程 VM 并重启 hermes-gateway.service
set -euo pipefail

PROJECT="${GCP_PROJECT:?请先设置环境变量 GCP_PROJECT}"
ZONE="${GCP_ZONE:-us-west1-b}"
VM_NAME="${VM_NAME:-hermes-bot}"
SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> 上传 SOUL.md 到 $VM_NAME"
gcloud compute scp --tunnel-through-iap --quiet \
  --zone="$ZONE" --project="$PROJECT" \
  "$SCRIPT_DIR/SOUL.md" "${VM_NAME}:~/.hermes/SOUL.md"

echo "==> 设置权限并重启 hermes-gateway.service"
gcloud compute ssh --tunnel-through-iap --quiet \
  --zone="$ZONE" --project="$PROJECT" "$VM_NAME" --command '
set -e
chmod 600 ~/.hermes/SOUL.md
sudo systemctl restart hermes-gateway.service
sleep 3
sudo systemctl is-active hermes-gateway.service
'
echo "==> 同步完成"
