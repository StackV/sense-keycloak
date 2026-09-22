#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

kc_version=${1:-${KC_VERSION:-}}
private_image=${PRIVATE_IMAGE:-}
realm_file=data/StackV-realm.json

[ -n "$kc_version" ] || fail "provide a Keycloak version as the first argument or KC_VERSION"
[ -n "$private_image" ] || fail "set PRIVATE_IMAGE to the private repository, without a tag"
[ -f "$realm_file" ] || fail "realm input is required at $realm_file"
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"
command -v shasum >/dev/null || fail "shasum is required"

realm_sha256="$(shasum -a 256 "$realm_file" | awk '{print $1}')"

# This target contains the realm export and must be pushed only to an access-controlled registry.
docker buildx build --platform=linux/amd64 --target realm --push \
  --secret "id=realm,src=$realm_file" \
  --build-arg KC_VERSION="$kc_version" \
  --build-arg REALM_SHA256="$realm_sha256" \
  -t "$private_image:latest" \
  -t "$private_image:$kc_version" \
  .
