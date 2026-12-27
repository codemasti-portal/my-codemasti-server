#!/usr/bin/env bash
# Runs ON the EC2 host (invoked via AWS SSM after a healthy container deploy).
# Safely installs 00-performance.conf + the target site conf, validates with `nginx -t`
# (auto-rolling back backups on failure), and reloads Nginx with zero downtime.
set -euo pipefail

PERF_SRC="${1:?Usage: apply-nginx-config.sh <perf-conf> <site-conf> <target-name> <cert-domain>}"
SITE_SRC="${2:?Missing site-conf path}"
TARGET_NAME="${3:?Missing target filename (e.g. codemasti-dev.conf)}"
CERT_DOMAIN="${4:?Missing cert domain (e.g. dev.server.codemasti.com)}"

LOCK_FILE="/tmp/codemasti-nginx.lock"
PERF_DST="/etc/nginx/conf.d/00-performance.conf"
SITE_DST="/etc/nginx/conf.d/${TARGET_NAME}"
CERT_FILE="/etc/letsencrypt/live/${CERT_DOMAIN}/fullchain.pem"

exec 201>"$LOCK_FILE"
flock -x 201

APPLY_SITE=1
if [[ ! -f "$CERT_FILE" ]]; then
  echo "WARN: Skipping ${TARGET_NAME} SSL sync because ${CERT_FILE} does not exist yet." >&2
  APPLY_SITE=0
fi

CHANGED=0
if [[ ! -f "$PERF_DST" ]] || ! cmp -s "$PERF_SRC" "$PERF_DST"; then
  CHANGED=1
fi
if [[ "$APPLY_SITE" -eq 1 ]]; then
  if [[ ! -f "$SITE_DST" ]] || ! cmp -s "$SITE_SRC" "$SITE_DST"; then
    CHANGED=1
  fi
fi

if [[ "$CHANGED" -eq 0 ]]; then
  echo "✓ Nginx config (${TARGET_NAME} + 00-performance.conf) already up to date."
  exit 0
fi

PERF_BAK="/tmp/00-performance.conf.bak.$$"
SITE_BAK="/tmp/${TARGET_NAME}.bak.$$"
HAD_PERF=0
HAD_SITE=0

if [[ -f "$PERF_DST" ]]; then
  sudo cp -a "$PERF_DST" "$PERF_BAK"
  HAD_PERF=1
fi
if [[ "$APPLY_SITE" -eq 1 && -f "$SITE_DST" ]]; then
  sudo cp -a "$SITE_DST" "$SITE_BAK"
  HAD_SITE=1
fi

sudo install -m 644 -o root -g root "$PERF_SRC" "$PERF_DST"
if [[ "$APPLY_SITE" -eq 1 ]]; then
  sudo install -m 644 -o root -g root "$SITE_SRC" "$SITE_DST"
fi

if ! sudo nginx -t; then
  echo "ERROR: nginx -t failed! Restoring previous Nginx config." >&2
  if [[ "$HAD_PERF" -eq 1 ]]; then
    sudo mv "$PERF_BAK" "$PERF_DST"
  else
    sudo rm -f "$PERF_DST"
  fi
  if [[ "$APPLY_SITE" -eq 1 ]]; then
    if [[ "$HAD_SITE" -eq 1 ]]; then
      sudo mv "$SITE_BAK" "$SITE_DST"
    else
      sudo rm -f "$SITE_DST"
    fi
  fi
  exit 1
fi

sudo rm -f "$PERF_BAK" "$SITE_BAK"
sudo systemctl reload nginx
echo "✓ Nginx reloaded with updated 00-performance.conf and ${TARGET_NAME}"
