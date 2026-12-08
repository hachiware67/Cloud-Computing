---
marp: true
theme: siuuu
paginate: true
title: Cloud Infrastructure for an E-Commerce Application
---

<!-- _class: title -->
<!-- _paginate: false -->

# Cloud Infrastructure for an<br>E-Commerce Application

<div class="sub">Implementation and Evaluation on Google Cloud</div>
<div class="rule"></div>
<div class="group">Group: siuuu<br>Nguyen Van Hoang (2352355)<br>Nguyen Hoang Danh (2352157)<br>Do Huu Di (2352162)</div>
<div class="meta">Ho Chi Minh City University of Technology<br>December 2026</div>

---

## Problems

- **Infrastructure management:** provision and redeploy resources consistently.
- **Scalability & availability:** handle demand changes and unhealthy instances.
- **Security & isolation:** keep data private and restrict access between tiers.
- **Observability:** use metrics, logs, and alarms to understand failures.

<div class="note"><b>Workload:</b> DIY Shop, a Spring Boot + React storefront with a seller dashboard and PostgreSQL.</div>

---

## A Cloud Project, Not a Web Shop Project

| | Web shop project | This cloud project |
|---|---|---|
| Question | Does the shop work? | Does it **keep working** under load and failures, with data kept private? |
| Built | Pages, cart, checkout | Network, autoscaling, autohealing, IAM, secrets, monitoring |
| Deliverable | Application code | **Infrastructure as code** + operations scripts |
| Runs on | One server or a laptop | 2–4 VMs in two zones, load balancer, managed database |
| Evidence | Feature walkthrough | **Measurements:** load test, failure tests, metrics, logs |
| The shop is | The product | The **workload under test** |

<div class="note"><b>Where the work went:</b> the shop already existed (~13,800 lines). This project added ~1,300 lines of Terraform and operations scripts, and changed ~200 lines of the shop so it can run on many machines at once.</div>

---

## From the AWS Plan to Google Cloud

| Planned (AWS) | Implemented (Google Cloud) |
|---|---|
| VPC, public + private subnets | VPC; VMs without external IPs, outbound via Cloud NAT |
| Application Load Balancer | Global external Application Load Balancer |
| EC2 Auto Scaling, 2 AZs | Regional Managed Instance Group, 2 zones, autoscaler + autohealing |
| Amazon RDS | Cloud SQL for PostgreSQL 16, private IP only |
| CloudFormation | Terraform (48 resources, one command) |
| Security groups, IAM roles | Firewall rules, dedicated service account, Secret Manager |
| CloudWatch | Cloud Monitoring + Cloud Logging (Ops Agent) |

<div class="note"><b>Why the change:</b> the AWS account needed a payment card; the Google Cloud free trial did not. Architecture and evaluation goals are unchanged.</div>

---

## Implemented Architecture

<div class="diagram" style="position:relative; height:450px;">
  <div class="box" style="left:0; top:150px; width:128px; height:70px;"><b>Users</b><span>HTTP / HTTPS</span></div>
  <div style="position:absolute; left:160px; top:0; width:976px; height:450px; border:2px dashed #b5b5b5; border-radius:8px;"></div>
  <div style="position:absolute; left:178px; top:9px; font-weight:600; font-size:17px; color:#2b2b2b;">GOOGLE CLOUD · asia-southeast1</div>
  <div class="panel" style="position:absolute; left:180px; top:44px; width:200px; height:390px;"><div class="panel-label" style="margin-top:8px;">Public ingress</div></div>
  <div class="panel" style="position:absolute; left:400px; top:44px; width:720px; height:390px;"><div class="panel-label" style="margin-top:8px;">Private application + data · no external IPs</div></div>
  <div class="box hot" style="left:196px; top:145px; width:168px; height:80px;"><b>Application<br>Load Balancer</b></div>
  <div class="box" style="left:450px; top:80px; width:220px; height:64px;"><b>App VM</b><span>zone a</span></div>
  <div style="position:absolute; left:450px; top:160px; width:220px; text-align:center; font-size:15px; line-height:1.3; color:#6b6b6b;">Managed Instance Group<br>autoscale 2–4 · autohealing</div>
  <div class="box" style="left:450px; top:226px; width:220px; height:64px;"><b>App VM</b><span>zone b</span></div>
  <div class="box" style="left:820px; top:150px; width:240px; height:70px;"><b>Cloud SQL</b><span>PostgreSQL · private IP</span></div>
  <div class="box small" style="left:420px; top:342px; width:160px; height:62px;"><b>Cloud NAT</b><span>outbound only</span></div>
  <div class="box small" style="left:592px; top:342px; width:160px; height:62px;"><b>Cloud Storage</b><span>images, releases</span></div>
  <div class="box small" style="left:764px; top:342px; width:160px; height:62px;"><b>Secret Manager</b><span>DB password</span></div>
  <div class="box small" style="left:936px; top:342px; width:170px; height:62px;"><b>Monitoring</b><span>logs, metrics</span></div>
  <svg style="position:absolute; left:0; top:0; width:1136px; height:450px; pointer-events:none;" viewBox="0 0 1136 450">
    <defs><marker id="ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#5a5a5a"/></marker></defs>
    <g stroke="#5a5a5a" stroke-width="2.2" fill="none" marker-end="url(#ah)">
      <path d="M128,185 H194"/>
      <path d="M364,175 H410 V112 H448"/>
      <path d="M364,195 H410 V258 H448"/>
      <path d="M670,112 H745 V175 H818"/>
      <path d="M670,258 H745 V195 H818"/>
    </g>
    <path d="M560,290 V338" stroke="#9a9a9a" stroke-width="1.8" stroke-dasharray="5 5" fill="none" marker-end="url(#ah)"/>
  </svg>
</div>
<div class="caption">Solid arrows: request path. Dashed: supporting services reached privately.<small>Database failover remains outside the scope (single-zone Cloud SQL with daily backups).</small></div>

---

## Infrastructure as Code

<div class="cols">
<div>

- **Terraform**, one file per tier; the whole stack is created, changed and deleted as a unit.
- **One command** per lifecycle step: `deploy.sh`, `pause.sh`, `resume.sh`, `destroy.sh`.
- **Zero-downtime releases:** a new jar creates a new instance template; the group rolls with surge 2, unavailable 0.

</div>
<div>

| Terraform file | Resources |
|---|---|
| `network.tf` (VPC, subnet, NAT, firewall) | 8 |
| `database.tf` (Cloud SQL) | 4 |
| `storage_secrets.tf` | 12 |
| `compute.tf` (template, group, autoscaler) | 7 |
| `load_balancer.tf` | 9 |
| `monitoring.tf` | 8 |
| **Total, one `terraform apply`** | **48** |

</div>
</div>

<div class="note"><b>Boot without images:</b> each VM installs Java and the Ops Agent, reads config from metadata, secrets from Secret Manager and the jar from a private bucket.</div>

---

## Security & Isolation

- **No public IPs on VMs:** only the load balancer is reachable from the Internet.
- **Firewall:** port 8081 open only to Google's load-balancer and health-check ranges; SSH only through Identity-Aware Proxy.
- **Database:** Cloud SQL with private IP only and TLS required; not reachable from outside the VPC.
- **Least privilege:** one service account; log/metric writer, two named secrets, read on releases, write on images.
- **Secrets:** generated DB password and seller password hash live in Secret Manager, never in code, metadata or images.

---

## Making the Application Scale Horizontally

<div class="cols" style="margin-top:4px;">
<div class="card"><h3>Shared sessions</h3><p>Seller logins stored in PostgreSQL (Spring Session JDBC): any VM serves a logged-in seller; replacing a VM logs nobody out.</p></div>
<div class="card"><h3>Shared files</h3><p>Product images in Cloud Storage instead of a VM's disk.</p></div>
</div>
<div class="cols" style="margin-top:24px;">
<div class="card"><h3>Behind a proxy</h3><p>Trusts forwarded headers; graceful shutdown lets in-flight requests finish when a VM leaves.</p></div>
<div class="card"><h3>Observable</h3><p>JSON logs with severity; <code>/api/health</code> reports which VM and zone answered.</p></div>
</div>

---

## Monitoring & Alerting

<div class="cols">
<div>

### Collected
- Load balancer: every request, latency, status, zone
- VMs: CPU, memory, disk (Ops Agent)
- Application logs, parsed with severity
- Cloud SQL: CPU, connections, slow queries
- One dashboard with all of the above

</div>
<div>

### Alert policies
- Site unreachable (uptime check)
- More than 5 server errors / min
- p95 latency above 1 s
- Application ERROR log entries
- Database CPU above 80 %

</div>
</div>

---

## Demo 1 · Load Balancing Across Zones

<div class="cols" style="gap:48px;">
<div>

### 200 requests to `/api/health`

<div style="margin-top:18px;">
<div style="display:flex; align-items:center; gap:14px; margin:14px 0;"><div style="width:170px; font-size:19px;">VM <code>hq2j</code><br><span style="color:#6b6b6b; font-size:16px;">zone a</span></div><div style="height:34px; width:288px; background:#b94a2e; border-radius:3px;"></div><b>96</b></div>
<div style="display:flex; align-items:center; gap:14px; margin:14px 0;"><div style="width:170px; font-size:19px;">VM <code>d07p</code><br><span style="color:#6b6b6b; font-size:16px;">zone b</span></div><div style="height:34px; width:312px; background:#d98c75; border-radius:3px;"></div><b>104</b></div>
</div>

<p style="font-size:20px; color:#6b6b6b;">Each response names the VM and zone that served it.</p>

</div>
<div>

### Logged in on one VM, served by any

- Seller logs in once through the load balancer, then calls the seller API 8 times: **all 8 return 200** while traffic is split ~50/50.
- Tested directly: log in on instance A, call instance B, then stop A: **B still accepts the session**.
- The session lives in PostgreSQL, not in one VM's memory.

</div>
</div>

<div class="note"><b>Same request path for every user:</b> one global IP → load balancer → healthy VMs in two zones.</div>

---

## Demo 2 · Autoscaling Under Load

<div class="cols" style="gap:18px; margin-top:6px;">
<div><div class="stat">304,352</div><div class="stat-label">requests in 15 min</div></div>
<div><div class="stat">0</div><div class="stat-label">failed requests</div></div>
<div><div class="stat">142 ms</div><div class="stat-label">p95 latency (k6)</div></div>
<div><div class="stat">2 → 4</div><div class="stat-label">VMs, within 3 min</div></div>
<div><div class="stat">~45 %</div><div class="stat-label">group CPU at peak load, 4 VMs (target 60 %)</div></div>
</div>

<svg viewBox="0 0 1040 300" style="width:100%; height:300px;">
<rect x="60.0" y="20" width="469.2" height="240" fill="#fbece7" opacity="0.6"/><text x="72.3" y="36" font-size="14" fill="#b94a2e">k6 load (150 virtual shoppers at peak)</text><line x1="60" x2="980" y1="260.0" y2="260.0" stroke="#e6e6e6"/><text x="52" y="265.0" font-size="14" fill="#6b6b6b" text-anchor="end">0</text><line x1="60" x2="980" y1="212.0" y2="212.0" stroke="#e6e6e6"/><text x="52" y="217.0" font-size="14" fill="#6b6b6b" text-anchor="end">100</text><line x1="60" x2="980" y1="164.0" y2="164.0" stroke="#e6e6e6"/><text x="52" y="169.0" font-size="14" fill="#6b6b6b" text-anchor="end">200</text><line x1="60" x2="980" y1="116.0" y2="116.0" stroke="#e6e6e6"/><text x="52" y="121.0" font-size="14" fill="#6b6b6b" text-anchor="end">300</text><line x1="60" x2="980" y1="68.0" y2="68.0" stroke="#e6e6e6"/><text x="52" y="73.0" font-size="14" fill="#6b6b6b" text-anchor="end">400</text><line x1="60" x2="980" y1="20.0" y2="20.0" stroke="#e6e6e6"/><text x="52" y="25.0" font-size="14" fill="#6b6b6b" text-anchor="end">500</text>
<polygon points="60.0,260.0 75.3,259.5 106.0,238.1 136.7,204.2 167.3,164.9 198.0,106.6 228.7,60.2 259.3,54.3 290.0,56.1 320.7,42.6 351.3,40.9 382.0,39.8 412.7,37.3 443.3,52.4 474.0,38.2 504.7,110.7 535.3,219.4 566.0,260.0 596.7,260.0 627.3,260.0 658.0,260.0 688.7,260.0 719.3,260.0 750.0,260.0 780.7,260.0 811.3,260.0 842.0,260.0 872.7,260.0 903.3,260.0 934.0,260.0 964.7,260.0 995.3,260.0 1010.6666666666666,260.0" fill="#b94a2e" fill-opacity="0.18" stroke="none"/>
<polyline points="75.3,259.5 106.0,238.1 136.7,204.2 167.3,164.9 198.0,106.6 228.7,60.2 259.3,54.3 290.0,56.1 320.7,42.6 351.3,40.9 382.0,39.8 412.7,37.3 443.3,52.4 474.0,38.2 504.7,110.7 535.3,219.4 566.0,260.0 596.7,260.0 627.3,260.0 658.0,260.0 688.7,260.0 719.3,260.0 750.0,260.0 780.7,260.0 811.3,260.0 842.0,260.0 872.7,260.0 903.3,260.0 934.0,260.0 964.7,260.0 995.3,260.0" fill="none" stroke="#b94a2e" stroke-width="2.5"/>
<polyline points="60.0,164.0 90.7,164.0 90.7,164.0 121.3,164.0 121.3,116.0 152.0,116.0 152.0,68.0 182.7,68.0 182.7,68.0 213.3,68.0 213.3,68.0 244.0,68.0 244.0,68.0 274.7,68.0 274.7,68.0 305.3,68.0 305.3,68.0 336.0,68.0 336.0,68.0 366.7,68.0 366.7,68.0 397.3,68.0 397.3,68.0 428.0,68.0 428.0,68.0 458.7,68.0 458.7,68.0 489.3,68.0 489.3,68.0 520.0,68.0 520.0,68.0 550.7,68.0 550.7,68.0 581.3,68.0 581.3,68.0 612.0,68.0 612.0,68.0 642.7,68.0 642.7,68.0 673.3,68.0 673.3,68.0 704.0,68.0 704.0,68.0 734.7,68.0 734.7,68.0 765.3,68.0 765.3,68.0 796.0,68.0 796.0,68.0 826.7,68.0 826.7,68.0 857.3,68.0 857.3,68.0 888.0,68.0 888.0,116.0 918.7,116.0 918.7,116.0 949.3,116.0 949.3,116.0 980.0,116.0 980.0,116.0 980.0,116.0" fill="none" stroke="#2b2b2b" stroke-width="3"/>
<text x="988" y="265.0" font-size="14" fill="#2b2b2b">0</text><text x="988" y="217.0" font-size="14" fill="#2b2b2b">1</text><text x="988" y="169.0" font-size="14" fill="#2b2b2b">2</text><text x="988" y="121.0" font-size="14" fill="#2b2b2b">3</text><text x="988" y="73.0" font-size="14" fill="#2b2b2b">4</text><text x="60.0" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">0</text><text x="213.3" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">5</text><text x="366.7" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">10</text><text x="520.0" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">15</text><text x="673.3" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">20</text><text x="826.7" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">25</text><text x="980.0" y="280" font-size="14" fill="#6b6b6b" text-anchor="middle">30</text>
<text x="52" y="14" font-size="14" fill="#b94a2e" text-anchor="end">req/s</text>
<text x="988" y="14" font-size="14" fill="#2b2b2b">VMs</text>
<text x="520.0" y="296" font-size="14" fill="#6b6b6b" text-anchor="middle">minutes since the test started</text>
<text x="250" y="96" font-size="14" fill="#2b2b2b">4 VMs within 3 min</text>
<text x="860" y="96" font-size="14" fill="#2b2b2b" text-anchor="end">scale-in after ~11 min idle</text>
</svg>

<div class="note"><b>Scale-in is deliberately slow:</b> 10 min stabilisation, at most one VM removed per 5 min, so a short dip in traffic does not shed capacity.</div>

---

## Demo 3 · Instance Failure and Recovery

<div style="font-size:18px; color:#6b6b6b; margin:-4px 0 4px;">Time until the broken VM's replacement served traffic again &nbsp;·&nbsp; <span style="color:#d98c75">■</span> detection &nbsp;<span style="color:#9a9a9a">■</span> Compute Engine replaces the VM &nbsp;<span style="color:#b94a2e">■</span> boot until healthy</div>
<div style="display:flex; align-items:center; margin:10px 0;"><div style="width:330px; font-size:18px; color:#2b2b2b;">Delete VM · packages installed at boot</div><div style="position:relative; height:30px; flex:1;"><div style="position:absolute; left:0px; width:166px; height:30px; background:#9a9a9a; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">replace 108 s</div><div style="position:absolute; left:167px; width:474px; height:30px; background:#b94a2e; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">boot 307 s</div><div style="position:absolute; left:649px; font-size:19px; font-weight:600; color:#2b2b2b; line-height:30px;">415 s</div></div></div>
<div style="display:flex; align-items:center; margin:10px 0;"><div style="width:330px; font-size:18px; color:#2b2b2b;">Delete VM · baked image</div><div style="position:relative; height:30px; flex:1;"><div style="position:absolute; left:0px; width:174px; height:30px; background:#9a9a9a; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">replace 113 s</div><div style="position:absolute; left:175px; width:140px; height:30px; background:#b94a2e; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">boot 91 s</div><div style="position:absolute; left:322px; font-size:19px; font-weight:600; color:#2b2b2b; line-height:30px;">204 s</div></div></div>
<div style="display:flex; align-items:center; margin:10px 0;"><div style="width:330px; font-size:18px; color:#2b2b2b;">Stop the app, VM alive · baked image</div><div style="position:relative; height:30px; flex:1;"><div style="position:absolute; left:0px; width:50px; height:30px; background:#d98c75; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">33 s</div><div style="position:absolute; left:51px; width:262px; height:30px; background:#9a9a9a; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">replace ~170 s</div><div style="position:absolute; left:315px; width:140px; height:30px; background:#b94a2e; border-radius:3px; color:#fff; font-size:15px; line-height:30px; text-align:center; overflow:hidden;">~91 s</div><div style="position:absolute; left:462px; font-size:19px; font-weight:600; color:#2b2b2b; line-height:30px;">294 s</div></div></div>

| Scenario | Probe requests | Failed | p95 latency |
|---|---|---|---|
| Delete VM · packages at boot | 1,079 | **0** | 158 ms |
| Delete VM · baked image | 558 | **0** | 164 ms |
| Stop app · baked image | 775 | **0** | 150 ms |

<div class="note"><b>Users saw no errors:</b> health checks removed the broken VM within seconds and the other VMs absorbed its traffic (5 probes/s through the load balancer).</div>

---

## Lessons from the Experiments

<div class="cols">
<div class="card"><h3>Boot CPU fooled the autoscaler</h3><p>A booting VM used 139–162 % CPU (package install, JVM start). With a 180 s warm-up the autoscaler read that as load and grew the group from 2 to 4 VMs with <b>no traffic</b>.</p></div>
<div class="card"><h3>Fix 1 · longer warm-up</h3><p>Autoscaler ignores a new VM's CPU for 360 s, longer than a boot.</p></div>
<div class="card"><h3>Fix 2 · baked image</h3><p>Java and the Ops Agent pre-installed (<code>build-image.sh</code>): VM created → healthy dropped from <b>307 s to 91 s</b>.</p></div>
</div>

<div class="note"><b>Remaining delay</b> is Compute Engine replacing the VM (110–170 s), outside the application's control.</div>

---

## Limitations & Next Steps

- **Database is a single point of failure:** enable Cloud SQL high availability (regional) for failover.
- **Image pipeline:** the baked image is built by a script; Packer + scheduled rebuilds would keep it patched.
- **HTTPS on a nip.io name:** a real domain with a managed certificate for production.
- **Manual releases:** deploy from CI with Workload Identity Federation instead of a laptop.
- **No edge protection:** Cloud Armor rate limiting and Cloud CDN for static files.

---

## Summary

- The planned three-tier design runs on Google Cloud, **fully defined in Terraform**.
- Traffic is **balanced across two zones**; the group **scales with demand** and **heals failed instances**.
- Application and data tiers are **private**; access is limited by **firewall rules and IAM**.
- **Metrics, logs, a dashboard and alerts** show what happens during load and failures.

<div class="note"><b>Result:</b> 304,352 requests under load and three failure experiments, with zero failed requests.</div>
