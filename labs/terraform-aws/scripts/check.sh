#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cache="$(cd ../.. && pwd)/.tools/terraform"
for tool in terraform terraform-docs trivy; do
  if [[ ! -x "$cache/bin/$tool" || ! -d "$cache/mirror" ]]; then
    echo "Missing $tool or provider mirror. Run ./scripts/bootstrap.sh first." >&2
    exit 1
  fi
done
mkdir -p "$cache/home"
cat > "$cache/offline.tfrc" <<CONFIG
disable_checkpoint = true
provider_installation {
  filesystem_mirror {
    path = "$cache/mirror"
    include = ["registry.terraform.io/hashicorp/aws"]
  }
}
CONFIG

# No inherited credentials, user plugins or overrides. Only the tools in
# the local cache and operating system utilities are available to CI.
set -- /usr/bin/env -i PATH="$cache/bin:/usr/bin:/bin" HOME="$cache/home" \
  CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1 TF_INPUT=0 \
  TF_CLI_CONFIG_FILE="$cache/offline.tfrc" \
  AWS_EC2_METADATA_DISABLED=true AWS_SHARED_CREDENTIALS_FILE=/dev/null \
  AWS_CONFIG_FILE=/dev/null "$(command -v python3)" -B -u scripts/ci.py "$@"

if [[ "$(uname -s)" == Darwin ]]; then
  exec /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$@"
fi
exec "$@"
