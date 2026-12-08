#!/usr/bin/env bash
# Runs ON the EC2 host (invoked via AWS SSM from GitHub Actions prod-server-deploy.yml).
# Pulls the production image from ECR, swaps codemasti-api on 127.0.0.1:5001 using
# ~/codemasti/.env, rolls back automatically if healthcheck fails, and deletes previous
# prod images from EC2 only after the new container is healthy.
# Never touches codemasti-api-dev (:5002) or its images.
set -euo pipefail

IMAGE_URI="${1:?Usage: deploy-prod-container.sh <image-uri> [aws-region]}"
AWS_REGION="${2:-ap-south-1}"

ENV_FILE="/home/ec2-user/codemasti/.env"
LOCK_FILE="/tmp/codemasti-prod.lock"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: Missing $ENV_FILE on EC2." >&2
  exit 1
fi

exec 200>"$LOCK_FILE"
flock -x 200

run_prod_container() {
  local img="$1"
  sudo docker run -d \
    --name codemasti-api \
    --restart unless-stopped \
    --env-file "$ENV_FILE" \
    -e NODE_ENV=production \
    -e PORT=5001 \
    -e TRUST_PROXY=1 \
    -p 127.0.0.1:5001:5001 \
    --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=64m \
    --cap-drop ALL \
    --security-opt no-new-privileges \
    --log-opt max-size=10m \
    --log-opt max-file=3 \
    "$img" >/dev/null
}

wait_for_health() {
  for _ in $(seq 1 30); do
    if curl -sf http://127.0.0.1:5001/health >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

PREV_IMAGE=$(sudo docker inspect --format='{{.Config.Image}}' codemasti-api 2>/dev/null || true)
PREV_IMAGE_ID=$(sudo docker inspect --format='{{.Image}}' codemasti-api 2>/dev/null || true)

REGISTRY="${IMAGE_URI%%/*}"
echo "→ Logging into ECR ($REGISTRY in $AWS_REGION)"
aws ecr get-login-password --region "$AWS_REGION" | sudo docker login --username AWS --password-stdin "$REGISTRY" >/dev/null

echo "→ Pulling production image: $IMAGE_URI"
sudo docker pull -q "$IMAGE_URI" >/dev/null

echo "→ Swapping codemasti-api container on 127.0.0.1:5001"
sudo docker rm -f codemasti-api >/dev/null 2>&1 || true
run_prod_container "$IMAGE_URI"

if ! wait_for_health; then
  echo "ERROR: New codemasti-api failed health check! Logs:" >&2
  sudo docker logs --tail 50 codemasti-api >&2 || true

  if [[ -n "$PREV_IMAGE" && "$PREV_IMAGE" != "$IMAGE_URI" ]]; then
    echo "→ Rolling back codemasti-api to previous image: $PREV_IMAGE" >&2
    sudo docker rm -f codemasti-api >/dev/null 2>&1 || true
    run_prod_container "$PREV_IMAGE"
    if wait_for_health; then
      echo "✓ Rollback succeeded; previous prod image is serving traffic again." >&2
    else
      echo "CRITICAL: Rollback health check also failed!" >&2
    fi
    sudo docker rmi -f "$IMAGE_URI" >/dev/null 2>&1 || true
  fi
  exit 1
fi

echo "→ Prod /health/db:"
curl -s http://127.0.0.1:5001/health/db; echo

# New prod container is healthy — delete previous prod images from EC2 to keep disk clean.
NEW_IMAGE_ID=$(sudo docker inspect --format='{{.Image}}' codemasti-api)
PROD_REPO="${IMAGE_URI%:*}"

echo "→ Removing previous production image(s) from EC2"
# Remove older tags of the prod ECR repo (never touches codemasti-api-dev)
sudo docker images --format '{{.Repository}}:{{.Tag}}' \
  | grep "^${PROD_REPO}:" \
  | grep -v "^${IMAGE_URI}$" \
  | xargs -r sudo docker rmi -f >/dev/null 2>&1 || true

# Remove legacy local build tags if they are not the running image
for legacy in "codemasti-api:latest" "codemasti-api:mumbai-cutover"; do
  LEGACY_ID=$(sudo docker image inspect --format='{{.Id}}' "$legacy" 2>/dev/null || true)
  if [[ -n "$LEGACY_ID" && "$LEGACY_ID" != "$NEW_IMAGE_ID" ]]; then
    sudo docker rmi -f "$legacy" >/dev/null 2>&1 || true
  fi
done

if [[ -n "$PREV_IMAGE_ID" && "$PREV_IMAGE_ID" != "$NEW_IMAGE_ID" ]]; then
  sudo docker rmi -f "$PREV_IMAGE_ID" >/dev/null 2>&1 || true
fi

sudo docker image prune -f >/dev/null 2>&1 || true

echo "→ Remaining Docker images on EC2:"
sudo docker images --format "table {{.Repository}}\t{{.Tag}}\t{{.ID}}\t{{.Size}}"
echo "✓ Production deploy complete (disk free: $(df -h / | awk 'NR==2{print $4 " / " $2 " (" $5 " used)"}'))"
