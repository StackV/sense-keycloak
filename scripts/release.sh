#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

usage() {
  printf '%s\n' 'Usage: scripts/release.sh [keycloak-version]'
  printf '%s\n' 'Build and push both AMD64 images, with version, major.minor, major, and latest tags.'
  printf '%s\n' 'Requires PUBLIC_IMAGE, PRIVATE_IMAGE, and a version argument or KC_VERSION (environment or .env).'
  printf '%s\n' 'The private repository must be access-controlled; data/StackV-realm.json is required.'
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
[ -n "$kc_version" ] || fail "provide a Keycloak version as the first argument or KC_VERSION"
[ -n "${PUBLIC_IMAGE:-}" ] || fail "set PUBLIC_IMAGE to the public repository, without a tag"
[ -n "${PRIVATE_IMAGE:-}" ] || fail "set PRIVATE_IMAGE to the private repository, without a tag"
[ "$PUBLIC_IMAGE" != "$PRIVATE_IMAGE" ] || fail "PUBLIC_IMAGE and PRIVATE_IMAGE must be different repositories"
[ -f data/StackV-realm.json ] || fail "realm input is required at data/StackV-realm.json"
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"
realm_checksum data/StackV-realm.json >/dev/null

# Validate both inputs before the first push. Stop immediately if either publication fails.
"$repo_dir/scripts/publish-public.sh" "$kc_version"
"$repo_dir/scripts/publish-realm.sh" "$kc_version"
