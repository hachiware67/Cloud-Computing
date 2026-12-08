#!/usr/bin/env bash
# Builds the jar and creates or updates the whole stack with Terraform.
# Re-run it after a code change: a new jar rolls out to the VMs with no downtime.
#
#   scripts/gcp/deploy.sh                 # plan, ask, apply
#   AUTO_APPROVE=1 scripts/gcp/deploy.sh  # no prompt
#   SKIP_BUILD=1 ...                      # reuse dist/diy-shop.jar
#   SELLER_PASSWORD=... (first run only)  # otherwise a random one is generated
source "$(dirname "$0")/common.sh"

echo "==> Enabling the Google Cloud APIs the stack uses (no-op when already on)"
gcloud services enable --project "$PROJECT" \
  compute.googleapis.com sqladmin.googleapis.com servicenetworking.googleapis.com \
  secretmanager.googleapis.com storage.googleapis.com logging.googleapis.com \
  monitoring.googleapis.com iam.googleapis.com iamcredentials.googleapis.com \
  cloudresourcemanager.googleapis.com

TFVARS="$TF_DIR/terraform.tfvars"
if [ ! -f "$TFVARS" ]; then
  SELLER_PASSWORD="${SELLER_PASSWORD:-$(openssl rand -hex 8)}"
  if command -v htpasswd >/dev/null; then
    HASH="$(htpasswd -bnBC 10 "" "$SELLER_PASSWORD" | tr -d ':\n')"
  else
    HASH="$(docker run --rm httpd:2.4-alpine htpasswd -bnBC 10 "" "$SELLER_PASSWORD" | tr -d ':\n')"
  fi
  umask 077
  cat > "$TFVARS" <<VARS
# Git-ignored. Seller dashboard login: seller / $SELLER_PASSWORD
project_id           = "$PROJECT"
seller_password_hash = "$HASH"
# alert_email        = "you@example.com"
VARS
  echo "==> Created $TFVARS (seller password: $SELLER_PASSWORD)"
fi

[ "${SKIP_BUILD:-0}" = 1 ] || "$ROOT/scripts/build-artifact.sh"

tf init -input=false -upgrade=false >/dev/null
if gcloud compute images describe-from-family "$NAME-base" --project "$PROJECT" >/dev/null 2>&1; then
  export TF_VAR_use_baked_image=true
  echo "==> Using baked image family $NAME-base"
fi
if [ "${AUTO_APPROVE:-0}" = 1 ]; then
  tf apply -input=false -auto-approve
else
  tf apply -input=false
fi

URL="$(tf_out url)"
echo "==> Waiting for $URL/api/health (first boot installs Java, ~5 min)"
for _ in $(seq 1 90); do
  if curl -sf --max-time 5 "$URL/api/health" >/dev/null; then
    echo "==> Up: $URL"
    echo "    HTTPS (after the certificate is active): $(tf_out https_url)"
    echo "    Dashboard: $(tf_out dashboard_url)"
    exit 0
  fi
  sleep 10
done
echo "Not healthy after 15 min. Check: gcloud compute instance-groups managed list-instances $(tf_out instance_group) --region $REGION" >&2
exit 1
