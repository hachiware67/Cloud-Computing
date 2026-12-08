#!/usr/bin/env bash
# Recovery experiment: keep calling the site through the load balancer, break
# one VM, and record every response until the group is back to full strength.
#
#   scripts/gcp/failure-test.sh delete     # delete a VM: the group recreates it
#   scripts/gcp/failure-test.sh stop-app   # stop the app on a VM (VM stays up):
#                                          # health checks fail, autohealing recreates it
#
# Writes results/failure-<mode>-<time>.csv (time, HTTP status, latency, instance)
# and prints a summary: failed requests, longest failure window, recovery time.
source "$(dirname "$0")/common.sh"
MODE="${1:-delete}"
DURATION="${DURATION:-600}"   # seconds of observation after the failure
MIG="$(tf_out instance_group)"; URL="$(tf_out url)"
OUT="$ROOT/results/failure-$MODE-$(date +%Y%m%d-%H%M%S).csv"
mkdir -p "$ROOT/results"

instances() {
  gcloud compute instance-groups managed list-instances "$MIG" --region "$REGION" \
    --format="value(instance.basename(),instance.segment(-3),instanceStatus,currentAction)"
}

echo "==> Group before the failure:"; instances
VICTIM="$(instances | head -1)"; VM="$(echo "$VICTIM" | cut -f1)"; ZONE="$(echo "$VICTIM" | cut -f2)"

echo "epoch,status,latency_s,instance" > "$OUT"
probe() {
  while true; do
    r="$(curl -s -o /tmp/diyshop-probe.json -w '%{http_code},%{time_total}' --max-time 5 "$URL/api/health" || echo "000,5")"
    inst="$(python3 -c 'import json;print(json.load(open("/tmp/diyshop-probe.json")).get("instanceId",""))' 2>/dev/null || true)"
    echo "$(date +%s.%N | cut -c1-14),$r,$inst" >> "$OUT"
    sleep 0.2
  done
}
probe & PROBE=$!
trap 'kill $PROBE 2>/dev/null || true' EXIT

sleep 15
T0=$(date +%s)
echo "==> $(date +%T) breaking $VM ($ZONE) with mode '$MODE'"
case "$MODE" in
  delete)   gcloud compute instances delete "$VM" --zone "$ZONE" --quiet ;;
  stop-app) gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --quiet --command "sudo systemctl stop diyshop" ;;
  *) echo "unknown mode $MODE" >&2; exit 1 ;;
esac

echo "==> Waiting until $VM serves traffic again through the load balancer (max ${DURATION}s)"
# The group reuses the instance name, so the victim answering again (after it
# stopped answering) means the replacement is booted, healthy and in rotation.
python3 - "$OUT" "$VM" "$T0" "$DURATION" <<'PY'
import csv, sys, time
path, vm, t0, limit = sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4])
gone = False
while time.time() - t0 < limit:
    time.sleep(5)
    rows = [r for r in csv.DictReader(open(path)) if float(r["epoch"]) >= t0]
    seen = [float(r["epoch"]) for r in rows if r["instance"] == vm]
    if not gone and (not seen or time.time() - max(seen) > 20):
        gone = True
    if gone and seen and max(seen) > time.time() - 5 and len(seen) > 2:
        break
PY
T1=$(date +%s)
sleep 10
kill $PROBE 2>/dev/null || true

echo "==> Group after recovery:"; instances
python3 - "$OUT" "$T0" "$T1" "$VM" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1])))
t0, t1, vm = float(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
seen = [float(r["epoch"]) for r in rows if r["instance"] == vm]
after = [t for t in seen if t >= t0 - 5]
gap = max(((b - a, a, b) for a, b in zip(after, after[1:])), default=None)
if gap and gap[0] > 20:
    print(f"{vm}: last answer {gap[1] - t0:+.0f}s, back in rotation {gap[2] - t0:+.0f}s after the failure")
fail = [r for r in rows if r["status"] != "200"]
longest = cur = 0.0; start = None
for r in rows:
    t = float(r["epoch"])
    if r["status"] != "200":
        start = start or t; cur = t - start; longest = max(longest, cur)
    else:
        start = None
lat = sorted(float(r["latency_s"]) for r in rows if r["status"] == "200")
p95 = lat[int(len(lat) * 0.95) - 1] if lat else 0
print(f"requests: {len(rows)}  failed: {len(fail)} ({100*len(fail)/max(len(rows),1):.2f}%)")
print(f"longest failure window: {longest:.1f}s   p95 latency: {p95*1000:.0f} ms")
print(f"experiment window: {t1 - t0:.0f}s after the failure")
print("instances that answered:", sorted({r['instance'] for r in rows if r['instance']}))
print("raw data:", sys.argv[1])
PY
