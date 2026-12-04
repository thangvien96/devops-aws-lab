#!/usr/bin/env bash
# bootstrap/verify.sh: kiểm tra máy có đạt mọi yêu cầu của Bài 9 không
set -uo pipefail          # không dùng -e: muốn chạy hết mọi bài kiểm tra dù có bài lỗi
[[ $EUID -eq 0 ]] || { echo "Cần chạy bằng sudo"; exit 1; }

DOMAIN="${DOMAIN:-myapp.local}"
PASS=0; FAIL=0

[[ -f /etc/devops-lab.env ]] && source /etc/devops-lab.env

t_role()      { aws sts get-caller-identity --query Arn --output text | grep -q 'assumed-role/lab-ec2-role/'; }
t_ssm_agent() { snap services amazon-ssm-agent | grep -q ' active'; }
t_s3_backup() {
  local f
  f=$(ls -t /var/backups/postgres/mydb_*.sql.gz 2>/dev/null | head -1)
  [[ -n $f && -n ${S3_BUCKET:-} ]] && aws s3 ls "s3://${S3_BUCKET}/postgres/$(basename "$f")"
}


check() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "✅ $desc"; PASS=$((PASS + 1))
  else
    echo "❌ $desc"; FAIL=$((FAIL + 1))
  fi
}

https_get()  { curl -sk --max-time 10 --resolve "${DOMAIN}:443:127.0.0.1" "https://${DOMAIN}$1"; }
https_code() { curl -sk --max-time 10 -o /dev/null -w '%{http_code}' --resolve "${DOMAIN}:443:127.0.0.1" "https://${DOMAIN}$1"; }

t_timezone()   { [[ $(timedatectl show -p Timezone --value) == "Asia/Ho_Chi_Minh" ]]; }
t_appuser()    { getent passwd appuser | grep -q '/usr/sbin/nologin$'; }
t_envfile()    { [[ $(stat -c '%U %a' /etc/myapp/app.env) == "root 600" ]]; }
t_tlskey()     { [[ $(stat -c '%U %a' /etc/nginx/certs/myapp.key) == "root 600" ]]; }
t_app_user()   { [[ $(ps -o user= -p "$(systemctl show -p MainPID --value myapp)") == "appuser" ]]; }
t_app_local()  { local l; l=$(ss -tlnH 'sport = :8080'); [[ -n $l ]] && ! grep -qvE '127\.0\.0\.1:8080' <<<"$l"; }
t_pg_local()   { local l; l=$(ss -tlnH 'sport = :5432'); [[ -n $l ]] && ! grep -qvE '(127\.0\.0\.1|\[::1\]):5432' <<<"$l"; }
t_redirect()   { [[ $(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' -H "Host: ${DOMAIN}" http://127.0.0.1/) == "301 https://${DOMAIN}/" ]]; }
t_health_db()  { https_get /actuator/health | grep -q '"db":{"status":"UP"}'; }
t_act_403()    { [[ $(https_code /actuator/env) == "403" ]]; }
t_ufw()        { local s; s=$(ufw status verbose); grep -q 'Status: active' <<<"$s" && grep -q 'deny (incoming)' <<<"$s"; }
t_ssh_nopass() { sshd -T | grep -qx 'passwordauthentication no'; }
t_ssh_noroot() { sshd -T | grep -qx 'permitrootlogin no'; }
t_cert_san()   { openssl x509 -in /etc/nginx/certs/myapp.crt -noout -ext subjectAltName | grep -q "DNS:${DOMAIN}"; }
t_backup()     {
  local f
  systemctl start db-backup.service || return 1
  f=$(find /var/backups/postgres -name 'mydb_*.sql.gz' -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)
  [[ -n $f ]] && gzip -t "$f"
}

echo "== Dịch vụ =="
for s in postgresql nginx myapp; do
  check "$s đang chạy"          systemctl is-active  --quiet "$s"
  check "$s tự chạy khi boot"   systemctl is-enabled --quiet "$s"
done
for t in db-backup myapp-healthcheck disk-alert cert-check; do
  check "Timer $t đã bật"       systemctl is-enabled --quiet "$t.timer"
done

echo "== Hệ thống & bảo mật =="
check "Múi giờ Asia/Ho_Chi_Minh"             t_timezone
check "appuser không đăng nhập được"          t_appuser
check "app.env: root, quyền 600"              t_envfile
check "Private key TLS: root, quyền 600"      t_tlskey
check "App chạy bằng appuser"                 t_app_user
check "App chỉ nghe ở 127.0.0.1:8080"         t_app_local
check "PostgreSQL chỉ nghe ở localhost"       t_pg_local
check "ufw bật, mặc định chặn chiều vào"      t_ufw
check "SSH: tắt password"                     t_ssh_nopass
check "SSH: cấm root"                         t_ssh_noroot

echo "== Web =="
check "nginx -t hợp lệ"                       nginx -t
check "Chứng chỉ có SAN ${DOMAIN}"            t_cert_san
check "HTTP → 301 sang HTTPS"                 t_redirect
check "/actuator/health có db UP"             t_health_db
check "/actuator/env bị chặn 403"             t_act_403

echo "== Vận hành =="
check "Backup chạy được và file nén hợp lệ"   t_backup
check "EC2 đang mang role lab-ec2-role"       t_role
check "SSM Agent đang chạy"                    t_ssm_agent
check "Bản backup mới nhất đã có trên S3"     t_s3_backup


echo
echo "Kết quả: ${PASS} đạt, ${FAIL} chưa đạt"
[[ $FAIL -eq 0 ]]
