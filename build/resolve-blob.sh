#!/usr/bin/env bash
# Resolves the VHDX layer of an Azure Linux minimal-os OCI artifact on MCR.
#
# Usage: resolve-blob.sh <tag> [arch]   (arch: amd64 by default)
# Prints two lines on stdout:
#   url=https://mcr.microsoft.com/v2/<repo>/blobs/sha256:<hex>
#   sha256=<hex>
#
# The layer digest IS the SHA-256 of the blob: passing it as upstream_sha256
# makes the shared build fail on any mismatch, so integrity rests on the
# content-addressed registry and the immutable tag the VERSION file pins.
# The blob URL redirects to Microsoft's CDN; the shared build follows it
# with `curl -fL`, no oras needed in the builder.

set -euo pipefail

TAG="${1:?usage: resolve-blob.sh <tag> [arch]}"
ARCH="${2:-amd64}"
REPO='azurelinux/catalog/minimal-os'
BASE="https://mcr.microsoft.com/v2/${REPO}"

ACCEPT_INDEX='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json'
ACCEPT_MANIFEST='application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'

top=$(curl -fsSL --retry 3 -H "Accept: ${ACCEPT_INDEX}, ${ACCEPT_MANIFEST}" "${BASE}/manifests/${TAG}")

# Multi-arch index: pick the linux/<arch> manifest. Single manifest: use it.
if [[ $(jq -r 'has("manifests")' <<<"$top") == "true" ]]; then
  digest=$(jq -r --arg a "$ARCH" \
    '.manifests[] | select(.platform.os == "linux" and .platform.architecture == $a) | .digest' <<<"$top" | head -n1)
  if [[ -z "$digest" ]]; then
    echo "::error::no linux/$ARCH entry in the index of $REPO:$TAG" >&2
    exit 1
  fi
  manifest=$(curl -fsSL --retry 3 -H "Accept: ${ACCEPT_MANIFEST}" "${BASE}/manifests/${digest}")
else
  manifest="$top"
fi

# One layer is expected (the disk). Prefer one whose title or media type
# says vhdx; fall back to the largest layer and warn.
layer=$(jq -c '[.layers[] | select(((.annotations["org.opencontainers.image.title"] // "") | test("vhdx$"; "i"))
                               or ((.mediaType // "") | test("vhdx"; "i")))][0] // empty' <<<"$manifest")
if [[ -z "$layer" ]]; then
  layer=$(jq -c '.layers | sort_by(.size) | last' <<<"$manifest")
  echo "::warning::no layer marked vhdx in $REPO:$TAG, using the largest: $(jq -r '.mediaType' <<<"$layer")" >&2
fi

blob=$(jq -r '.digest' <<<"$layer")
if [[ ! "$blob" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "::error::unexpected layer digest '$blob' in $REPO:$TAG" >&2
  exit 1
fi

echo "Layer: $(jq -r '.mediaType' <<<"$layer"), $(jq -r '.size' <<<"$layer") bytes, title $(jq -r '.annotations["org.opencontainers.image.title"] // "-"' <<<"$layer")" >&2
printf 'url=%s/blobs/%s\n' "$BASE" "$blob"
printf 'sha256=%s\n' "${blob#sha256:}"
