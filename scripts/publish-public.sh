#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

usage() {
  printf '%s\n' 'Usage: PUBLIC_IMAGE=<repository> scripts/publish-public.sh <keycloak-version>'
  printf '%s\n' 'Build and push the realm-free AMD64 image with version, major.minor, major, and latest tags.'
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
esac
[ "$#" -le 1 ] || fail "expected at most one Keycloak version"

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"
source "$repo_dir/scripts/image-common.sh"
load_image_env "$repo_dir/.env"

kc_version=${1:-${KC_VERSION:-}}
public_image=${PUBLIC_IMAGE:-}

[ -n "$kc_version" ] || fail "provide a Keycloak version as the first argument or KC_VERSION"
[ -n "$public_image" ] || fail "set PUBLIC_IMAGE to the public repository, without a tag"
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"

# The public target contains the optimized Keycloak configuration and SENSE theme, but no realm export.
build_tag_args "$public_image" "$kc_version"
docker buildx build --platform=linux/amd64 --target public --push \
  --build-arg KC_VERSION="$kc_version" \
  "${IMAGE_TAG_ARGS[@]}" \
  .
