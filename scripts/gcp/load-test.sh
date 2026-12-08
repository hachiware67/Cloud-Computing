#!/usr/bin/env bash
# Autoscaling experiment: runs loadtest/storefront.js (k6 in Docker) against the
# load balancer while sampling the instance group every 15 s, then prints a
# per-minute table: requests/s, p95 latency, errors, VMs running.
#
#   scripts/gcp/load-test.sh            # PEAK_VUS=150 by default
#   PEAK_VUS=250 scripts/gcp/load-test.sh
#
# Raw data: results/load-<time>-k6.csv (every request), results/load-<time>-vms.csv
source "$(dirname "$0")/common.sh"
MIG="$(tf_out instance_group)"; URL="$(tf_out url)"
STAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p "$ROOT/results"
K6CSV="results/load-$STAMP-k6.csv"; VMCSV="$ROOT/results/load-$STAMP-vms.csv"

echo "epoch,running,total" > "$VMCSV"
sample() {
  while true; do
    list="$(gcloud compute instance-groups managed list-instances "$MIG" --region "$REGION" --format='value(instanceStatus)' 2>/dev/null || true)"
    echo "$(date +%s),$(echo "$list" | grep -c RUNNING),$(echo "$list" | grep -c .)" >> "$VMCSV"
    sleep 15
  done
}
sample & SAMPLER=$!
trap 'kill $SAMPLER 2>/dev/null || true' EXIT

docker run --rm -i -v "$ROOT/results:/results" -e BASE_URL="$URL" -e PEAK_VUS="${PEAK_VUS:-150}" \
  grafana/k6 run --quiet --out "csv=/$K6CSV" --summary-export "/results/load-$STAMP-summary.json" - \
  < "$ROOT/loadtest/storefront.js" || true

echo "==> Load finished; watching scale-in for ${COOLDOWN:-900}s"
sleep "${COOLDOWN:-900}"
kill $SAMPLER 2>/dev/null || true

python3 "$ROOT/scripts/gcp/summarize-load.py" "$ROOT/$K6CSV" "$VMCSV" | tee "$ROOT/results/load-$STAMP-summary.txt"
