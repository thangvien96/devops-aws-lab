#!/usr/bin/env bash
# Cảnh báo khi chứng chỉ TLS sắp hết hạn.
# Cách dùng: cert-check.sh [domain] [host] [số ngày]
set -euo pipefail

DOMAIN="${1:-myapp.local}"
HOST="${2:-127.0.0.1}"
DAYS="${3:-30}"

log() { echo "$(date '+%F %T') [cert-check] $*"; }

if ! CERT=$(openssl s_client -connect "${HOST}:443" -servername "$DOMAIN" </dev/null 2>/dev/null | openssl x509); then
  log "LỖI: không lấy được chứng chỉ của $DOMAIN tại ${HOST}:443"
  exit 2
fi

END=$(openssl x509 -noout -enddate <<<"$CERT" | cut -d= -f2)

if openssl x509 -noout -checkend $((DAYS * 86400)) <<<"$CERT" >/dev/null; then
  log "OK: chứng chỉ $DOMAIN hết hạn lúc $END"
else
  log "CẢNH BÁO: chứng chỉ $DOMAIN còn dưới $DAYS ngày (hết hạn lúc $END)"
  exit 1
fi
