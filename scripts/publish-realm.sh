#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

usage() {
  printf '%s\n' 'Usage: PRIVATE_IMAGE=<repository> scripts/publish-realm.sh <keycloak-version>'
  printf '%s\n' 'Build and push the credential-bearing AMD64 image to a private registry with version, major.minor, major, and latest tags.'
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
private_image=${PRIVATE_IMAGE:-}
realm_file=data/StackV-realm.json

[ -n "$kc_version" ] || fail "provide a Keycloak version as the first argument or KC_VERSION"
[ -n "$private_image" ] || fail "set PRIVATE_IMAGE to the private repository, without a tag"
[ -f "$realm_file" ] || fail "realm input is required at $realm_file"
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"

realm_sha256="$(realm_checksum "$realm_file")"

# This target contains the realm export and must be pushed only to an access-controlled registry.
build_tag_args "$private_image" "$kc_version"
docker buildx build --platform=linux/amd64 --target realm --push \
  --secret "id=realm,src=$realm_file" \
  --build-arg KC_VERSION="$kc_version" \
  --build-arg REALM_SHA256="$realm_sha256" \
  "${IMAGE_TAG_ARGS[@]}" \
  .
