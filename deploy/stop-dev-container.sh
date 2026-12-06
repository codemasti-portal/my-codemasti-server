#!/usr/bin/env bash
# Runs ON the EC2 host (invoked via AWS SSM from dev-server-down.yml OR the 6h auto-stop timer).
# 100% idempotent: safe to run repeatedly, after manual teardown, or concurrently with timers.
# Never touches the production codemasti-api container (:5001) or its images.
set -euo pipefail

LOCK_FILE="/tmp/codemasti-dev.lock"

exec 200>"$LOCK_FILE"
flock -x 200

# Cancel any pending timer unit without killing this service if launched by the timer itself.
sudo systemctl stop codemasti-dev-autostop.timer >/dev/null 2>&1 || true

if sudo docker ps -a --format '{{.Names}}' | grep -qx 'codemasti-api-dev'; then
  echo "→ Stopping and removing codemasti-api-dev"
  sudo docker rm -f codemasti-api-dev >/dev/null 2>&1 || true
else
  echo "→ codemasti-api-dev is already stopped/removed (no-op)"
fi

# Remove any local codemasti-api-dev images to keep EC2 disk usage at baseline
DEV_IMAGES=$(sudo docker images --format '{{.Repository}}:{{.Tag}}' | grep 'codemasti-api-dev' || true)
if [[ -n "$DEV_IMAGES" ]]; then
  echo "→ Removing local dev images"
  echo "$DEV_IMAGES" | xargs -r sudo docker rmi -f >/dev/null 2>&1 || true
fi

sudo docker image prune -f >/dev/null 2>&1 || true

if curl -sf http://127.0.0.1:5001/health >/dev/null 2>&1; then
  echo "✓ Prod codemasti-api (:5001) is healthy and untouched."
else
  echo "WARN: Prod codemasti-api (:5001) health check did not return 200!" >&2
fi

echo "✓ Dev teardown complete (disk free: $(df -h / | awk 'NR==2{print $4 " / " $2 " (" $5 " used)"}'))"
