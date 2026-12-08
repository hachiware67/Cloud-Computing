#!/usr/bin/env bash
# Boot script for every application VM (runs on each boot as root).
# Configuration comes from instance metadata, secrets from Secret Manager, the
# jar from the private artifacts bucket. Nothing is baked into the image.
set -euo pipefail

md() { curl -sf -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/$1"; }
attr() { md "instance/attributes/$1"; }

APP_DIR=/opt/diyshop
LOG_DIR=/var/log/diyshop
mkdir -p "$APP_DIR" "$LOG_DIR"

# ---------- Packages (first boot only) ----------
if ! command -v java >/dev/null; then
  apt-get update -q
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q openjdk-17-jre-headless
fi
if ! systemctl list-unit-files google-cloud-ops-agent.service >/dev/null 2>&1; then
  curl -sSfo /tmp/add-ops-agent-repo.sh https://dl.google.com/cloudagents/add-google-cloud-ops-agent-repo.sh
  bash /tmp/add-ops-agent-repo.sh --also-install
fi

# ---------- Ops Agent: ship the JSON app log with proper severity ----------
cat > /etc/google-cloud-ops-agent/config.yaml <<'YAML'
logging:
  receivers:
    diyshop-app:
      type: files
      include_paths: [/var/log/diyshop/app.log]
  processors:
    parse-ecs:
      type: parse_json
    severity:
      type: modify_fields
      fields:
        severity:
          move_from: jsonPayload.log.level
          map_values:
            WARN: WARNING
  service:
    pipelines:
      diyshop:
        receivers: [diyshop-app]
        processors: [parse-ecs, severity]
metrics:
  receivers:
    hostmetrics:
      type: hostmetrics
      collection_interval: 60s
  service:
    pipelines:
      default_pipeline:
        receivers: [hostmetrics]
YAML
systemctl restart google-cloud-ops-agent

# ---------- Application artifact and configuration ----------
gcloud storage cp "gs://$(attr artifact-bucket)/$(attr artifact-object)" "$APP_DIR/app.jar.new" --quiet
mv "$APP_DIR/app.jar.new" "$APP_DIR/app.jar"

secret() { gcloud secrets versions access latest --secret="$1" --quiet; }

id -u diyshop >/dev/null 2>&1 || useradd --system --home "$APP_DIR" --shell /usr/sbin/nologin diyshop

# printf %q quotes every value for the shell, so BCrypt's '$' survives intact.
umask 077
{
  printf 'export %s=%q\n' \
    SPRING_DATASOURCE_URL "jdbc:postgresql://$(attr db-host):5432/$(attr db-name)" \
    SPRING_DATASOURCE_USERNAME "$(attr db-user)" \
    SPRING_DATASOURCE_PASSWORD "$(secret "$(attr db-password-secret)")" \
    SPRING_DATASOURCE_HIKARI_MAXIMUM_POOL_SIZE 8 \
    DIY_SHOP_SELLER_USERNAME "$(attr seller-username)" \
    DIY_SHOP_SELLER_PASSWORD_HASH "$(secret "$(attr seller-password-hash-secret)")" \
    BANK_TRANSFER_BANK_NAME "$(attr bank-name)" \
    BANK_TRANSFER_BANK_CODE "$(attr bank-code)" \
    BANK_TRANSFER_BANK_BIN "$(attr bank-bin)" \
    BANK_TRANSFER_ACCOUNT_NUMBER "$(attr bank-account-number)" \
    BANK_TRANSFER_ACCOUNT_NAME "$(attr bank-account-name)" \
    IMAGE_STORAGE_PROVIDER gcs \
    IMAGE_STORAGE_GCS_BUCKET "$(attr images-bucket)" \
    LOGGING_FILE_NAME "$LOG_DIR/app.log" \
    LOGGING_STRUCTURED_FORMAT_FILE ecs \
    INSTANCE_ID "$(md instance/name)" \
    AVAILABILITY_ZONE "$(md instance/zone | awk -F/ '{print $NF}')"
} > /etc/diyshop.env
chown diyshop /etc/diyshop.env
umask 022
chown -R diyshop "$APP_DIR" "$LOG_DIR"

cat > "$APP_DIR/run.sh" <<'RUN'
#!/usr/bin/env bash
set -a
. /etc/diyshop.env
exec java -XX:MaxRAMPercentage=70 -Duser.timezone=Asia/Ho_Chi_Minh -jar /opt/diyshop/app.jar
RUN
chmod 755 "$APP_DIR/run.sh"

cat > /etc/systemd/system/diyshop.service <<'UNIT'
[Unit]
Description=DIY Shop Spring Boot application
After=network-online.target
Wants=network-online.target

[Service]
User=diyshop
ExecStart=/opt/diyshop/run.sh
Restart=on-failure
RestartSec=5
TimeoutStopSec=30
SuccessExitStatus=143

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable diyshop
systemctl restart diyshop
