#!/usr/bin/env bash
# Runs ON the EC2 host (invoked via AWS SSM from GitHub Actions dev-server-up.yml).
# Pulls the dev image from ECR, starts codemasti-api-dev on 127.0.0.1:5002 with strict
# resource caps and ~/codemasti/.env.dev, and optionally schedules an idempotent auto-stop timer.
# Never touches the production codemasti-api container (:5001).
set -euo pipefail

IMAGE_URI="${1:?Usage: start-dev-container.sh <image-uri> [enable-schedulers] [auto-stop-hours] [aws-region]}"
ENABLE_SCHEDULERS="${2:-false}"
AUTO_STOP_HOURS="${3:-6}"
AWS_REGION="${4:-ap-south-1}"

ENV_FILE="/home/ec2-user/codemasti/.env.dev"
STOP_SCRIPT="/home/ec2-user/codemasti/scripts/stop-dev-container.sh"
LOCK_FILE="/tmp/codemasti-dev.lock"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: Missing $ENV_FILE on EC2." >&2
  exit 1
fi

if [[ "$ENABLE_SCHEDULERS" == "true" ]]; then
  DISABLE_SCHEDULERS_VAL="false"
else
  DISABLE_SCHEDULERS_VAL="true"
fi

# Serialize start/stop operations so manual and auto teardown can never interleave.
exec 200>"$LOCK_FILE"
flock -x 200

REGISTRY="${IMAGE_URI%%/*}"
echo "→ Logging into ECR ($REGISTRY in $AWS_REGION)"
aws ecr get-login-password --region "$AWS_REGION" | sudo docker login --username AWS --password-stdin "$REGISTRY" >/dev/null

echo "→ Pulling dev image: $IMAGE_URI"
sudo docker pull -q "$IMAGE_URI" >/dev/null

echo "→ Recreating codemasti-api-dev on 127.0.0.1:5002 (DISABLE_SCHEDULERS=$DISABLE_SCHEDULERS_VAL)"
sudo docker rm -f codemasti-api-dev >/dev/null 2>&1 || true

# Clean older local dev images (other tags/digests of the same ECR repo) before starting
DEV_REPO="${IMAGE_URI%:*}"
sudo docker images --format '{{.Repository}}:{{.Tag}}' \
  | grep "^${DEV_REPO}:" \
  | grep -v "^${IMAGE_URI}$" \
  | xargs -r sudo docker rmi -f >/dev/null 2>&1 || true

sudo docker run -d \
  --name codemasti-api-dev \
  --restart no \
  --memory=384m \
  --cpus=0.75 \
  --env-file "$ENV_FILE" \
  -e NODE_ENV=production \
  -e PORT=5002 \
  -e TRUST_PROXY=1 \
  -e DISABLE_SCHEDULERS="$DISABLE_SCHEDULERS_VAL" \
  -p 127.0.0.1:5002:5002 \
  --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,size=64m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --log-opt max-size=10m \
  --log-opt max-file=3 \
  "$IMAGE_URI" >/dev/null

# Wait for dev container health endpoint
DEV_OK=0
for _ in $(seq 1 30); do
  if curl -sf http://127.0.0.1:5002/health >/dev/null 2>&1; then
    DEV_OK=1
    break
  fi
  sleep 2
done

if [[ "$DEV_OK" -ne 1 ]]; then
  echo "ERROR: codemasti-api-dev failed health check. Recent logs:" >&2
  sudo docker logs --tail 50 codemasti-api-dev >&2 || true
  exit 1
fi

echo "→ Dev /health/db:"
curl -s http://127.0.0.1:5002/health/db; echo

# Reset any existing auto-stop timer, then schedule a fresh one-shot timer if requested.
sudo systemctl stop codemasti-dev-autostop.timer >/dev/null 2>&1 || true
sudo systemctl reset-failed codemasti-dev-autostop.timer codemasti-dev-autostop.service >/dev/null 2>&1 || true

if [[ "$AUTO_STOP_HOURS" =~ ^[1-9][0-9]*$ ]]; then
  sudo systemd-run \
    --unit=codemasti-dev-autostop \
    --description="Auto-stop CodeMasti dev API container after ${AUTO_STOP_HOURS}h" \
    --on-active="${AUTO_STOP_HOURS}h" \
    /bin/bash "$STOP_SCRIPT" >/dev/null
  echo "→ Scheduled idempotent auto-stop timer for ${AUTO_STOP_HOURS}h from now."
else
  echo "→ Auto-stop timer disabled (AUTO_STOP_HOURS=$AUTO_STOP_HOURS)."
fi

# Verify prod container is completely untouched and healthy
if curl -sf http://127.0.0.1:5001/health >/dev/null 2>&1; then
  echo "✓ Prod codemasti-api (:5001) is healthy and untouched."
else
  echo "WARN: Prod codemasti-api (:5001) health check did not return 200!" >&2
fi

echo "✓ codemasti-api-dev is running on 127.0.0.1:5002"
