#!/usr/bin/env bash
# bootstrap/setup.sh: đưa một máy Ubuntu 24.04 về đúng trạng thái mong muốn.
# Chạy lại bao nhiêu lần cũng được (idempotent).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# Tự đoán <username>/devops-aws-lab từ địa chỉ git đã clone về
detect_repo() {
  local url
  url=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)
  url="${url%.git}"
  echo "${url#*github.com[:/]}"
}

GITHUB_REPO="${GITHUB_REPO:-$(detect_repo)}"
APP_VERSION="${APP_VERSION:-v0.2.0}"
DOMAIN="${DOMAIN:-myapp.local}"
APP_CHANGED=0

log() { echo "$(date '+%F %T') [setup] $*"; }
[[ $EUID -eq 0 ]] || { echo "Cần chạy bằng root (sudo)"; exit 1; }
[[ -n "$GITHUB_REPO" ]] || { echo "Không xác định được GITHUB_REPO"; exit 1; }
export DEBIAN_FRONTEND=noninteractive

setup_base() {
  log "Múi giờ và các gói cơ bản"
  timedatectl set-timezone Asia/Ho_Chi_Minh
  apt-get update -y
  apt-get install -y openjdk-21-jre-headless nginx postgresql ufw curl openssl
}

setup_users() {
  log "appuser và thư mục"
  id appuser &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin appuser
  install -d -o appuser -g appuser -m 755 /opt/myapp /opt/myapp/logs
  install -d -o root -g root -m 755 /etc/myapp
}

setup_postgres() {
  log "PostgreSQL"
  systemctl enable --now postgresql
  local exists
  exists=$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='mydb'")
  [[ "$exists" == "1" ]] || runuser -u postgres -- createdb mydb
}

setup_secrets() {
  if [[ -f /etc/myapp/app.env ]]; then
    log "app.env đã tồn tại, giữ nguyên secret hiện tại"
    return 0
  fi
  log "Sinh mật khẩu DB và tạo app.env"
  local pw
  pw=$(openssl rand -hex 16)
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'myapp') THEN
    CREATE ROLE myapp LOGIN;
  END IF;
END \$\$;
ALTER ROLE myapp WITH LOGIN PASSWORD '${pw}';
ALTER DATABASE mydb OWNER TO myapp;
SQL
  ( umask 077
    cat > /etc/myapp/app.env <<EOF
JAVA_OPTS=-Xms128m -Xmx512m
SERVER_ADDRESS=127.0.0.1
SERVER_PORT=8080
SERVER_FORWARD_HEADERS_STRATEGY=framework
SPRING_DATASOURCE_URL=jdbc:postgresql://localhost:5432/mydb
SPRING_DATASOURCE_USERNAME=myapp
SPRING_DATASOURCE_PASSWORD=${pw}
MANAGEMENT_ENDPOINT_HEALTH_SHOW_COMPONENTS=always
EOF
  )
  chown root:root /etc/myapp/app.env
  chmod 600 /etc/myapp/app.env
  APP_CHANGED=1
}

install_app() {
  log "Tải app ${APP_VERSION} từ ${GITHUB_REPO}"
  local url="https://github.com/${GITHUB_REPO}/releases/download/${APP_VERSION}/app.jar"
  local tmp
  tmp=$(mktemp)
  curl -fsSL --retry 3 "$url" -o "$tmp"
  if ! cmp -s "$tmp" /opt/myapp/app.jar; then
    install -o appuser -g appuser -m 644 "$tmp" /opt/myapp/app.jar
    APP_CHANGED=1
  fi
  rm -f "$tmp"
  # Luôn ép lại quyền: sửa được cả khi ai đó lỡ tay chmod sai
  chown appuser:appuser /opt/myapp/app.jar
  chmod 644 /opt/myapp/app.jar
}

install_ops() {
  log "Script và systemd unit"
  install -o root -g root -m 755 "$REPO_DIR"/scripts/*.sh /usr/local/bin/
  local before after t
  before=$(cat /etc/systemd/system/myapp.service 2>/dev/null || true)
  install -o root -g root -m 644 "$REPO_DIR"/systemd/* /etc/systemd/system/
  after=$(cat /etc/systemd/system/myapp.service)
  [[ "$before" == "$after" ]] || APP_CHANGED=1
  systemctl daemon-reload
  for t in "$REPO_DIR"/systemd/*.timer; do
    systemctl enable --now "$(basename "$t")"
  done
}

setup_tls() {
  install -d -m 755 /etc/nginx/certs
  if [[ ! -f /etc/nginx/certs/myapp.crt ]]; then
    log "Tạo chứng chỉ self-signed cho ${DOMAIN}"
    openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
      -keyout /etc/nginx/certs/myapp.key -out /etc/nginx/certs/myapp.crt \
      -subj "/CN=${DOMAIN}" -addext "subjectAltName=DNS:${DOMAIN}" 2>/dev/null
  fi
  chown root:root /etc/nginx/certs/myapp.key
  chmod 600 /etc/nginx/certs/myapp.key
}

setup_nginx() {
  log "nginx"
  install -m 644 "$REPO_DIR/nginx/myapp.conf" /etc/nginx/sites-available/myapp
  ln -sf /etc/nginx/sites-available/myapp /etc/nginx/sites-enabled/myapp
  rm -f /etc/nginx/sites-enabled/default
  nginx -t
  systemctl enable nginx
  systemctl reload-or-restart nginx
}

setup_firewall() {
  log "Firewall"
  ufw default deny incoming
  ufw default allow outgoing
  ufw allow OpenSSH
  ufw allow 80/tcp
  ufw allow 443/tcp
  ufw --force enable
}

setup_ssh() {
  log "SSH hardening"
  install -m 644 "$REPO_DIR/config/sshd-hardening.conf" /etc/ssh/sshd_config.d/00-hardening.conf
  sshd -t
  systemctl restart ssh
}

start_app() {
  log "Khởi động app"
  systemctl reset-failed myapp 2>/dev/null || true
  if [[ $APP_CHANGED -eq 1 ]]; then
    systemctl restart myapp
  fi
  systemctl enable --now myapp
}

install_awscli() {
  if command -v aws >/dev/null; then return 0; fi
  log "Cài AWS CLI v2"
  apt-get install -y unzip
  local tmp
  tmp=$(mktemp -d)
  curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o "$tmp/awscliv2.zip"
  unzip -q "$tmp/awscliv2.zip" -d "$tmp"
  "$tmp/aws/install" --update
  rm -rf "$tmp"
}


main() {
  cd /tmp
  setup_base; install_awscli; setup_users; setup_postgres; setup_secrets; install_app
  install_ops; setup_tls; setup_nginx; setup_firewall; setup_ssh; start_app
  log "✅ Hoàn tất"
}
main "$@"
