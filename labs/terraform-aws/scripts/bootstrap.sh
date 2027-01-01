#!/usr/bin/env bash
# The only network step. Download only pinned public tool releases.
set -euo pipefail
cd "$(dirname "$0")/../../.."
cache="$PWD/.tools/terraform"
mirror="$cache/mirror/registry.terraform.io/hashicorp/aws"
mkdir -p "$mirror" "$cache/bin"
cd "$cache"

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) platform=darwin_arm64 ;;
  Linux-x86_64) platform=linux_amd64 ;;
  *) echo "Supported hosts: Apple Silicon macOS, x86_64 Linux" >&2; exit 1 ;;
esac

fetch_archive() {
  local base=$1 file=$2 checksum=$3
  if [[ ! -f "$file" ]]; then
    curl --fail --silent --show-error --location --retry 2 \
      "$base/$file" -o "$file.part"
    printf '%s  %s\n' "$checksum" "$file.part" | shasum -a 256 -c -
    mv "$file.part" "$file"
  else
    printf '%s  %s\n' "$checksum" "$file" | shasum -a 256 -c -
  fi
}

# SHA-256 values from the two HashiCorp release manifests.
if [[ "$platform" == darwin_arm64 ]]; then
  cli=1ec818694f4905a016f34daf131ea6e8a058d1c8fb031eca3b63a19d1f22d184
  aws=293b633822e6340a9b2678d9961f403cd3600351632c9fe6f39d19bc81fc38a2
else
  cli=c020da3e2b9e6ab1484119034bfe4233aa2b1669fc10e2455edded020ccd0510
  aws=6b59582cebdf72fbd59bb5d857c2e6c9e1621d3e6aac0ebd74ec86616de80c6a
fi
fetch_archive https://releases.hashicorp.com/terraform/1.17.3 "terraform_1.17.3_${platform}.zip" "$cli"
unzip -oq "terraform_1.17.3_${platform}.zip" terraform -d bin
fetch_archive https://releases.hashicorp.com/terraform-provider-aws/6.75.0 "terraform-provider-aws_6.75.0_${platform}.zip" "$aws"
ln -f "terraform-provider-aws_6.75.0_${platform}.zip" "$mirror/"

# Upstream GitHub release asset digests. Never use a floating "latest" URL.
if [[ "$platform" == darwin_arm64 ]]; then
  scanner=macOS-ARM64
  trivy_hash=83a0ed9b360e31c07b9bdfed3dadea01136f83fbe3b7f6f57112b2aa033783c5
  docs_hash=b2d2c6a618f331cacb2f766102a8e917fec758bca9573e3e539a799ae4bce225
else
  scanner=Linux-64bit
  trivy_hash=c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6
  docs_hash=246f1a3211c9dbbed4c4af82b856dbd40acda78816ac8cdb5203c2869b659c76
fi
docs_archive="terraform-docs-v0.25.1-${platform/_/-}.tar.gz"
trivy_archive="trivy_0.77.0_${scanner}.tar.gz"
fetch_archive https://github.com/terraform-docs/terraform-docs/releases/download/v0.25.1 "$docs_archive" "$docs_hash"
tar -xzf "$docs_archive" -C bin terraform-docs
fetch_archive https://github.com/aquasecurity/trivy/releases/download/v0.77.0 "$trivy_archive" "$trivy_hash"
tar -xzf "$trivy_archive" -C bin trivy
