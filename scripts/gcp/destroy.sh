#!/usr/bin/env bash
# Deletes every resource of the stack. Data (orders, uploaded images) is lost;
# the demo catalogue comes back on the next deploy.
#   AUTO_APPROVE=1 scripts/gcp/destroy.sh   # no prompt
source "$(dirname "$0")/common.sh"
# Terraform reads the jar path even when destroying; any file will do.
[ -f "$ROOT/dist/diy-shop.jar" ] || { mkdir -p "$ROOT/dist"; : > "$ROOT/dist/diy-shop.jar"; }
if [ "${AUTO_APPROVE:-0}" = 1 ]; then
  tf destroy -input=false -auto-approve
else
  tf destroy -input=false
fi
