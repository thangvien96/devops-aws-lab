#!/usr/bin/env bash
set -euo pipefail

DB_NAME="${1:-mydb}"
BACKUP_DIR="/var/backups/postgres"
KEEP_DAYS=7
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
FILE="${BACKUP_DIR}/${DB_NAME}_${TIMESTAMP}.sql.gz"

log() { echo "$(date '+%F %T') [backup] $*"; }

# Script lỗi giữa chừng thì xóa file backup dở dang, tránh tưởng nhầm là backup tốt
cleanup() {
  local rc=$?
  if [[ $rc -ne 0 && -f "$FILE" ]]; then
    rm -f "$FILE"
    log "LỖI (exit $rc): đã xóa file dở dang $FILE"
  fi
}
trap cleanup EXIT

cd /tmp                          # tránh cảnh báo khi user postgres không vào được thư mục hiện tại
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"          # chỉ root đọc được, vì backup chứa toàn bộ dữ liệu

log "Bắt đầu backup database '$DB_NAME'"
runuser -u postgres -- pg_dump "$DB_NAME" | gzip > "$FILE"

gzip -t "$FILE"                  # kiểm tra file nén không bị hỏng
SIZE=$(du -h "$FILE" | cut -f1)
log "Hoàn tất: $FILE ($SIZE)"

DELETED=$(find "$BACKUP_DIR" -name "${DB_NAME}_*.sql.gz" -mtime +"$KEEP_DAYS" -print -delete | wc -l)
log "Đã xóa $DELETED bản backup cũ hơn $KEEP_DAYS ngày"
