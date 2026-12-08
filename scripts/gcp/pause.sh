#!/usr/bin/env bash
# Stops what costs money by the hour but keeps all data:
# VMs scaled to 0, Cloud SQL stopped. Still billed: load balancer rule, disks.
# Undo with scripts/gcp/resume.sh.
source "$(dirname "$0")/common.sh"
MIG="$(tf_out instance_group)"; DB="$(tf_out db_instance)"

gcloud compute instance-groups managed update-autoscaling "$MIG" --region "$REGION" --mode off --quiet
gcloud compute instance-groups managed resize "$MIG" --region "$REGION" --size 0 --quiet
gcloud sql instances patch "$DB" --activation-policy NEVER --quiet
echo "==> Paused. Resume with scripts/gcp/resume.sh"
