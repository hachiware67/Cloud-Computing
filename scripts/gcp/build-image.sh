#!/usr/bin/env bash
# Bakes the application base image: Debian 12 + Java 17 + Ops Agent. New VMs
# then only download the jar and start, instead of installing packages at boot.
# Needs the stack's subnet (run after the first deploy). Re-run to refresh the
# image; Terraform picks the newest image of the family on the next deploy.
source "$(dirname "$0")/common.sh"
ZONE="${ZONE:-$REGION-a}"
VM="$NAME-image-builder-$(date +%s)"
FAMILY="$NAME-base"
IMAGE="$FAMILY-$(date +%Y%m%d-%H%M%S)"

cat > /tmp/$VM.sh <<'BOOT'
#!/usr/bin/env bash
set -e
apt-get update -q
DEBIAN_FRONTEND=noninteractive apt-get install -y -q openjdk-17-jre-headless
curl -sSfo /tmp/add-ops-agent-repo.sh https://dl.google.com/cloudagents/add-google-cloud-ops-agent-repo.sh
bash /tmp/add-ops-agent-repo.sh --also-install
apt-get clean
shutdown -h now
BOOT

echo "==> Creating builder VM $VM (no external IP, installs through Cloud NAT)"
gcloud compute instances create "$VM" --zone "$ZONE" --machine-type e2-medium \
  --image-family debian-12 --image-project debian-cloud \
  --subnet "$NAME-app-subnet" --no-address --shielded-secure-boot \
  --metadata-from-file startup-script=/tmp/$VM.sh --quiet
rm -f /tmp/$VM.sh

echo "==> Waiting for the install to finish and the VM to power off"
for _ in $(seq 1 60); do
  [ "$(gcloud compute instances describe "$VM" --zone "$ZONE" --format='value(status)')" = TERMINATED ] && break
  sleep 10
done

echo "==> Creating image $IMAGE in family $FAMILY"
gcloud compute images create "$IMAGE" --family "$FAMILY" --source-disk "$VM" --source-disk-zone "$ZONE" \
  --storage-location "$REGION" --quiet
gcloud compute instances delete "$VM" --zone "$ZONE" --quiet
echo "==> Done. Run scripts/gcp/deploy.sh to roll the VMs onto the new image."
