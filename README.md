# devops-aws-lab

Repo thực hành lộ trình DevOps trên AWS: app Spring Boot + PostgreSQL chạy sau nginx HTTPS,
dựng lại toàn bộ server chỉ từ repo bằng cloud-init.

## Cấu trúc

```
app/                 Source Spring Boot (web, actuator, data-jpa, postgresql)
bootstrap/
  cloud-init.yaml    Dán vào User data của EC2: clone repo rồi chạy setup.sh
  setup.sh           Đưa máy Ubuntu 24.04 về đúng trạng thái mong muốn (idempotent)
  verify.sh          Tự kiểm tra máy đạt mọi yêu cầu
  break.sh           Gây sự cố ngẫu nhiên để luyện xử lý
config/              Mẫu app.env và cấu hình SSH hardening
nginx/myapp.conf     Reverse proxy HTTPS cho myapp.local
scripts/             backup, healthcheck, disk-alert, cert-check
systemd/             Unit cho app và 4 timer
.github/workflows/   ci (shellcheck + build), release (tag v* → app.jar)
```

## Phát hành app

```bash
git tag v0.2.0
git push origin v0.2.0
```

Workflow `release` tự build và tạo GitHub Release `v0.2.0` có file `app.jar`.

## Dựng server

1. EC2 Ubuntu 24.04, `t3.small`, Security Group mở 22 (IP của bạn), 80, 443.
2. Advanced details → User data: dán `bootstrap/cloud-init.yaml` (đã thay `<username>`).
3. Vào máy, chờ cloud-init và chấm điểm:

```bash
cloud-init status --wait --long
sudo bash /opt/devops-aws-lab/bootstrap/verify.sh
```

## Quy tắc

- Không commit secret. Mật khẩu DB sinh ngẫu nhiên ngay trên server.
- Sửa server bằng cách sửa repo qua Pull Request, rồi `git pull` + chạy lại `setup.sh`.
