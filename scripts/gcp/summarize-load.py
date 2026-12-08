"""Per-minute table from a k6 CSV and the VM sample CSV of scripts/gcp/load-test.sh."""
import csv
import sys
from collections import defaultdict

k6_path, vm_path = sys.argv[1], sys.argv[2]
reqs = defaultdict(list)    # minute -> durations (ms)
fails = defaultdict(int)
for row in csv.DictReader(open(k6_path)):
    if row["metric_name"] == "http_req_duration":
        reqs[int(float(row["timestamp"])) // 60].append(float(row["metric_value"]))
    elif row["metric_name"] == "http_req_failed" and row["metric_value"] == "1":
        fails[int(float(row["timestamp"])) // 60] += 1

vms = defaultdict(list)
for row in csv.DictReader(open(vm_path)):
    vms[int(row["epoch"]) // 60].append(int(row["running"]))

minutes = sorted(set(reqs) | set(vms))
start = minutes[0]
print(f"{'min':>4} {'req/s':>7} {'p95 ms':>8} {'errors':>7} {'VMs':>4}")
for m in minutes:
    d = sorted(reqs.get(m, []))
    p95 = d[int(len(d) * 0.95) - 1] if d else 0
    v = max(vms[m]) if vms.get(m) else ""
    print(f"{m - start:>4} {len(d) / 60:>7.1f} {p95:>8.0f} {fails.get(m, 0):>7} {v!s:>4}")
total = sum(len(v) for v in reqs.values())
print(f"total requests {total}, failed {sum(fails.values())} ({100 * sum(fails.values()) / max(total, 1):.3f}%)")
