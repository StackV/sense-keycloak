#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

kc_version=${1:-${KC_VERSION:-}}
public_image=${PUBLIC_IMAGE:-}

[ -n "$kc_version" ] || fail "provide a Keycloak version as the first argument or KC_VERSION"
[ -n "$public_image" ] || fail "set PUBLIC_IMAGE to the public repository, without a tag"
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"

# The public target contains the optimized Keycloak configuration and SENSE theme, but no realm export.
docker buildx build --platform=linux/amd64 --target public --push \
  --build-arg KC_VERSION="$kc_version" \
  -t "$public_image:latest" \
  -t "$public_image:$kc_version" \
  .
