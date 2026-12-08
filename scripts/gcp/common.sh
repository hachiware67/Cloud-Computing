# Shared settings for the scripts in scripts/gcp. Source, don't run.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TF_DIR="$ROOT/infra/terraform"
PROJECT="${PROJECT:-$(gcloud config get-value project 2>/dev/null)}"
REGION="${REGION:-asia-southeast1}"
NAME="${NAME:-diyshop}"
[ -n "$PROJECT" ] || { echo "No project: run 'gcloud config set project <id>' or set PROJECT" >&2; exit 1; }
tf() { terraform -chdir="$TF_DIR" "$@"; }
# .terraform/ (provider plugins) is not kept in the repository; fetch it on first use.
[ -d "$TF_DIR/.terraform" ] || tf init -input=false >/dev/null
tf_out() { tf output -raw "$1"; }
