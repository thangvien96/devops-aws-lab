#!/usr/bin/env bash
set -euo pipefail

SERVICE="${1:-myapp}"
URL="${2:-http://127.0.0.1:8080/actuator/health}"
MAX_TRIES=3
WAIT=5

log() { echo "$(date '+%F %T') [healthcheck] $*"; }

is_healthy() {
  local body
  body=$(curl -fsS --max-time 5 "$URL" 2>/dev/null) || return 1
  [[ "$body" == *'"status":"UP"'* ]]
}

# Nếu app đang tắt hoặc đang khởi động thì không can thiệp
state=$(systemctl is-active "$SERVICE" || true)
if [[ "$state" != "active" ]]; then
  log "$SERVICE đang ở trạng thái '$state', bỏ qua"
  exit 0
fi

for ((i=1; i<=MAX_TRIES; i++)); do
  if is_healthy; then
    log "$SERVICE OK"
    exit 0
  fi
  log "Lần $i/$MAX_TRIES: $SERVICE không phản hồi UP, thử lại sau ${WAIT}s"
  sleep "$WAIT"
done

log "$SERVICE không khỏe sau $MAX_TRIES lần thử → restart"
systemctl restart "$SERVICE"
exit 1
