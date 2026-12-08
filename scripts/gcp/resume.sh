#!/usr/bin/env bash
# Starts Cloud SQL again and hands the VM count back to the autoscaler.
source "$(dirname "$0")/common.sh"
MIG="$(tf_out instance_group)"; DB="$(tf_out db_instance)"; URL="$(tf_out url)"

gcloud sql instances patch "$DB" --activation-policy ALWAYS --quiet
gcloud compute instance-groups managed update-autoscaling "$MIG" --region "$REGION" --mode on --quiet
echo "==> Waiting for $URL/api/health"
for _ in $(seq 1 60); do
  curl -sf --max-time 5 "$URL/api/health" >/dev/null && { echo "==> Up: $URL"; exit 0; }
  sleep 10
done
echo "Still not healthy after 10 min" >&2; exit 1
