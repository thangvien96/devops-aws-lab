#!/usr/bin/env bash
# Cảnh báo khi ổ đĩa vượt ngưỡng. Cách dùng: disk-alert.sh [ngưỡng %] [mount point]
set -euo pipefail

THRESHOLD="${1:-80}"
MOUNT="${2:-/}"

log() { echo "$(date '+%F %T') [disk-alert] $*"; }

USAGE=$(df --output=pcent "$MOUNT" | tail -1 | tr -dc '0-9')

if [[ $USAGE -ge $THRESHOLD ]]; then
  log "CẢNH BÁO: $MOUNT đã dùng ${USAGE}% (ngưỡng ${THRESHOLD}%)"
  exit 1
fi
log "OK: $MOUNT đã dùng ${USAGE}% (ngưỡng ${THRESHOLD}%)"
