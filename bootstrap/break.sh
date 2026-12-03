#!/usr/bin/env bash
# ⚠️ ĐỪNG ĐỌC KỸ FILE NÀY trước khi làm bài! Chỉ chạy trên máy lab.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Chạy bằng sudo"; exit 1; }
N=$(( RANDOM % 7 + 1 ))
echo "$N" > /root/.fault
case $N in
  1) systemctl stop postgresql ;;
  2) chmod 000 /opt/myapp/app.jar; systemctl restart myapp || true ;;
  3) sed -i 's/127.0.0.1:8080/127.0.0.1:8081/' /etc/nginx/sites-available/myapp; systemctl reload nginx ;;
  4) ufw delete allow 443/tcp >/dev/null ;;
  5) sed -i 's/^SERVER_PORT=.*/SERVER_PORT=abc/' /etc/myapp/app.env; systemctl restart myapp || true ;;
  6) systemctl stop myapp-healthcheck.timer; kill -STOP "$(systemctl show -p MainPID --value myapp)" ;;
  7) rm -f /etc/nginx/sites-enabled/myapp; systemctl reload nginx ;;
esac
echo "💥 Đã gây ra một sự cố. Bắt đầu điều tra đi!"
