#!/usr/bin/env bash
# Prints the latest upstream Azure Linux 4 base disk image version on stdout.
#
# Microsoft publishes the Azure Linux VHDX base images as OCI artifacts on
# MCR (Microsoft Container Registry), not as plain files:
#   3.0: mcr.microsoft.com/azurelinux/3.0/image/minimal-os:<tag>
#   4.0: mcr.microsoft.com/azurelinux/catalog/minimal-os:4-<YYYYMMDDNN>
# (see microsoft/azure-linux-image-tools#954). We list the repository tags
# through the anonymous OCI distribution API and keep the highest
# `4-<10 digits>` tag, which becomes VERSION as is (e.g. 4-2026101604).
#
# Runs in the upstream-watch reusable workflow (no KVM needed): keep
# it portable bash + curl + jq only.

set -euo pipefail

REPO='azurelinux/catalog/minimal-os'
URL="https://mcr.microsoft.com/v2/${REPO}/tags/list"

json=$(curl -fsSL --retry 3 "$URL")
latest=$(printf '%s' "$json" \
  | jq -r '.tags[]' \
  | grep -E '^4-[0-9]{10}$' \
  | sort -V \
  | tail -n1)

if [[ -z "$latest" ]]; then
  echo "::error::no 4-<YYYYMMDDNN> tag found in $URL, upstream may have changed the layout" >&2
  exit 1
fi

printf '%s\n' "$latest"
