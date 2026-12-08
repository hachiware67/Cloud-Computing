# Cloud infrastructure (Google Cloud)

The DIY Shop runs on Google Cloud as a three-tier workload: a public load balancer, an autoscaled application tier across two zones with no public IPs, and a private PostgreSQL database. Everything is provisioned with Terraform from [`terraform/`](terraform/) and operated with the scripts in [`../scripts/gcp/`](../scripts/gcp/).

## Architecture

```mermaid
flowchart LR
    U[Users] -->|HTTP / HTTPS| LB[External Application<br/>Load Balancer<br/>global IP]
    subgraph VPC[diyshop-vpc, asia-southeast1]
        subgraph APP[app subnet 10.10.0.0/24, no external IPs]
            VM1[VM zone a]
            VM2[VM zone b]
            VMn[... up to 4<br/>autoscaled]
        end
        NAT[Cloud NAT<br/>outbound only]
    end
    LB --> VM1 & VM2 & VMn
    VM1 & VM2 & VMn -->|private IP, TLS| SQL[(Cloud SQL<br/>PostgreSQL 16<br/>private IP only)]
    VM1 & VM2 & VMn -.->|Private Google Access| GCS[Cloud Storage<br/>images + releases]
    VM1 & VM2 & VMn -.-> SM[Secret Manager]
    VM1 & VM2 & VMn -.->|Ops Agent| MON[Cloud Logging<br/>Cloud Monitoring]
    APP -.-> NAT
```

| Concern (project slide) | Google Cloud implementation | Terraform file |
|---|---|---|
| Provision consistently | Terraform, one `apply` builds the whole stack | all |
| Public ingress | Global external Application Load Balancer, HTTP + optional HTTPS (managed certificate on `<ip>.nip.io`) | `load_balancer.tf` |
| Two availability zones | Regional Managed Instance Group over `asia-southeast1-a` and `-b` | `compute.tf` |
| Auto Scaling | Regional autoscaler: 2–4 VMs, target 60 % CPU, scale-in limited to 1 VM per 5 min | `compute.tf` |
| Unhealthy instances | LB health check (5 s) removes a VM from rotation; autohealing (3 × 10 s) recreates it | `compute.tf`, `load_balancer.tf` |
| Private application + data tiers | VMs without external IPs; Cloud SQL with private IP only, TLS required | `network.tf`, `database.tf` |
| Restrict access between tiers | Firewall: only Google LB/health-check ranges reach port 8081; SSH only via IAP; DB reachable only inside the VPC | `network.tf` |
| IAM | Dedicated VM service account: log/metric writer, read on its two secrets and the release bucket, write on the image bucket. Nothing else | `compute.tf`, `storage_secrets.tf` |
| Secrets | DB password (generated) and seller password hash in Secret Manager, read by VMs at boot; never in metadata or the image | `storage_secrets.tf` |
| Metrics, logs, alarms | Ops Agent ships JSON app logs and memory/disk metrics; LB request logs; VPC flow logs; uptime check; 5 alert policies; dashboard | `monitoring.tf` |
| Zero-downtime deploys | New jar → new instance template → rolling update with surge 2, unavailable 0 | `compute.tf` |

Database failover is out of scope, as in the project proposal: Cloud SQL is single-zone (`ZONAL`), with daily backups.

### What the application needed to run this way

- **Shared sessions.** Seller logins are stored in PostgreSQL (Spring Session JDBC, migration `V10`), so any VM can serve a logged-in seller and a replaced VM logs nobody out.
- **Shared image storage.** Product images go to Cloud Storage (`GcsProductImageStorage`) instead of a VM's disk.
- **Behind a proxy.** `server.forward-headers-strategy=framework` and graceful shutdown, so in-flight requests finish when a VM is removed.
- **One artifact.** `scripts/build-artifact.sh` bundles the React storefront into the Spring Boot jar; `SpaFallbackConfig` serves client-side routes.
- **Visible load balancing.** `/api/health` returns the answering VM's name and zone.

## Deploy from scratch

1. **Install the tools** (macOS shown; any OS with the same tools works):

   ```bash
   brew install --cask google-cloud-sdk
   brew install hashicorp/tap/terraform    # Terraform >= 1.6
   ```

   Also needed: Node.js 20+ and Docker Desktop (running). Docker builds the jar, so no local JDK is required.

2. **Have a Google Cloud project with billing enabled.** A free-trial account works.

3. **Log in and select the project** (two browser logins: one for `gcloud`, one for Terraform):

   ```bash
   gcloud auth login
   gcloud auth application-default login
   gcloud config set project <PROJECT_ID>
   gcloud auth application-default set-quota-project <PROJECT_ID>
   ```

4. **Deploying to a different project than the group's?** Delete the group's Terraform state first, or Terraform will look for resources that are not in your project:

   ```bash
   rm -f infra/terraform/terraform.tfstate* infra/terraform/terraform.tfvars
   ```

5. **Deploy** (~15–20 min the first time, mostly Cloud SQL creation):

   ```bash
   scripts/gcp/deploy.sh
   ```

   It enables the required APIs, generates a seller password (printed once and kept as a comment in `infra/terraform/terraform.tfvars`), builds the jar, shows the Terraform plan and asks before applying, then waits until the site answers and prints its URL and dashboard link.

6. **Recommended: bake the base image**, so new VMs start in ~90 s instead of ~5 min:

   ```bash
   scripts/gcp/build-image.sh
   scripts/gcp/deploy.sh          # rolls the VMs onto the image, no downtime
   ```

7. **Use it:** open the printed URL; the seller dashboard is at `/seller/login` (user `seller`, password from step 5).

8. **When finished:** `scripts/gcp/pause.sh` to stop paying for VMs and the database, or `scripts/gcp/destroy.sh` to delete everything.

## Operating it

| Task | Command | Time |
|---|---|---|
| Create or update everything | `scripts/gcp/deploy.sh` | ~15–20 min first time; a release rolls in a few minutes |
| Stop paying for VMs and DB, keep data | `scripts/gcp/pause.sh` | 1 min |
| Start again | `scripts/gcp/resume.sh` | ~5 min |
| Delete everything | `scripts/gcp/destroy.sh` | ~10 min |
| Bake the base image (Java + Ops Agent) | `scripts/gcp/build-image.sh`, then `deploy.sh` | ~5 min + rolling update |

**Baked image.** Without it, every new VM installs Java and the Ops Agent at boot (~5 min from creation to healthy). `build-image.sh` bakes them into the `diyshop-base` image family; `deploy.sh` uses that family automatically when it exists, and a VM is then healthy ~90 s after creation. Measured: 307 s → 91 s.

**Autoscaler warm-up.** A booting VM runs at 140–160 % CPU. The autoscaler ignores new VMs for 360 s (`cooldown_period`); with 180 s it mistook boot CPU for load and grew an idle group from 2 to 4 VMs.

The first `deploy.sh` writes `infra/terraform/terraform.tfvars` (Git-ignored) with the project ID and a generated seller password, printed once and kept as a comment in that file. Set `alert_email` there to receive alerts.

Terraform state is local (`infra/terraform/terraform.tfstate`, Git-ignored) and contains the database password: keep it on one machine, or move it to a GCS backend if several people deploy.

### Rough cost (asia-southeast1)

| Item | Per day while running |
|---|---|
| 2 × e2-small VMs | ~$1.0 |
| Cloud SQL db-g1-small + 10 GB SSD | ~$0.9 |
| Load balancer forwarding rules | ~$0.6 |
| Cloud NAT, logs, metrics, storage | < $0.3 |

Paused: about $0.7 per day (forwarding rules, disks). Destroyed: nothing.

## Demonstrations

### 1. Load balancing across zones

```bash
URL=$(terraform -chdir=infra/terraform output -raw url)
for i in $(seq 10); do curl -s $URL/api/health; echo; done
```

Each answer names the VM and zone that served it.

### 2. Autoscaling under load

```bash
scripts/gcp/load-test.sh     # k6 in Docker + instance-count sampling, per-minute summary
```

The test ramps to 150 virtual shoppers (`PEAK_VUS` to change) over 15 minutes. On the dashboard, CPU rises past 60 %, *Instances in the group* climbs from 2 towards 4, latency recovers, and after the load ends the group scales back to 2 (one VM per 5 minutes).

### 3. Instance failure and recovery

```bash
scripts/gcp/failure-test.sh delete     # a VM disappears
scripts/gcp/failure-test.sh stop-app   # the app dies but the VM stays up
```

The script probes `/api/health` five times a second through the load balancer while it breaks one VM, waits for the group to recover, and reports failed requests, the longest failure window and the recovery time. Raw data goes to `results/`.

### 4. Monitoring

- Dashboard: `terraform -chdir=infra/terraform output -raw dashboard_url`
- Logs Explorer: `log_id("diyshop-app")` for application logs, `resource.type="http_load_balancer"` for every request.
- Alerts: *Monitoring → Alerting*. A quick trigger is the failure test in `stop-app` mode, or many requests to a non-existent product.
