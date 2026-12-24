#!/usr/bin/env bash
# 一键创建 GCP Always Free VM (e2-micro) 与最小权限 Service Account (roles/aiplatform.user)
set -euo pipefail

PROJECT="${GCP_PROJECT:?请先设置环境变量 GCP_PROJECT}"
ZONE="${GCP_ZONE:-us-west1-b}"
VM_NAME="${VM_NAME:-hermes-bot}"
SA_NAME="${SA_NAME:-hermes-vertex-sa}"
SA_EMAIL="${SA_NAME}@${PROJECT}.iam.gserviceaccount.com"

echo "==> 启用 Compute Engine 与 Vertex AI API"
gcloud services enable compute.googleapis.com aiplatform.googleapis.com \
  --project="$PROJECT" --quiet

echo "==> 创建最小权限 Service Account (仅 roles/aiplatform.user)"
if ! gcloud iam service-accounts describe "$SA_EMAIL" --project="$PROJECT" >/dev/null 2>&1; then
  gcloud iam service-accounts create "$SA_NAME" \
    --display-name="Hermes Agent Vertex AI SA" \
    --project="$PROJECT" --quiet
  sleep 5
fi
gcloud projects add-iam-policy-binding "$PROJECT" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/aiplatform.user" \
  --condition=None --quiet >/dev/null

echo "==> 创建 Always Free Ubuntu 24.04 LTS VM ($VM_NAME)"
gcloud compute instances create "$VM_NAME" \
  --project="$PROJECT" \
  --zone="$ZONE" \
  --machine-type=e2-micro \
  --image-family=ubuntu-2404-lts-amd64 \
  --image-project=ubuntu-os-cloud \
  --boot-disk-size=30GB \
  --boot-disk-type=pd-standard \
  --network-interface=network-tier=STANDARD,subnet=default \
  --service-account="$SA_EMAIL" \
  --scopes=https://www.googleapis.com/auth/cloud-platform \
  --tags="$VM_NAME" \
  --quiet

echo "==> 完成！接下来 SSH 登录配置 Swap、UFW 并安装 Hermes Agent："
echo "gcloud compute ssh --tunnel-through-iap $VM_NAME --zone=$ZONE --project=$PROJECT"
