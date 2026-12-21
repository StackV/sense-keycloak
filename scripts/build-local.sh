#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

usage() {
  printf '%s\n' 'Usage: scripts/build-local.sh [public|realm|all]'
  printf '%s\n' 'Build and load AMD64 images locally, without pushing. Default: public.'
  printf '%s\n' 'realm and all require data/StackV-realm.json and produce a credential-bearing image.'
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
esac
[ "$#" -le 1 ] || fail "expected at most one build target"
target=${1:-public}
case "$target" in
  public|realm|all) ;;
  *) usage >&2; fail "unknown build target: $target" ;;
esac

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"
source "$repo_dir/scripts/image-common.sh"
load_image_env "$repo_dir/.env"

realm_file=data/StackV-realm.json
public_image=${PUBLIC_IMAGE:-sense-keycloak-platform}
private_image=${PRIVATE_IMAGE:-sense-keycloak}

if [ "$target" != public ]; then
  [ -f "$realm_file" ] || fail "realm input is required at $realm_file"
fi
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"

kc_version=${KC_VERSION:-}
if [ -z "$kc_version" ]; then
  while IFS= read -r line; do
    case "$line" in
      'ARG KC_VERSION='*)
        kc_version=${line#ARG KC_VERSION=}
        break
        ;;
    esac
  done < Dockerfile
fi

[ -n "$kc_version" ] || fail "set KC_VERSION or define ARG KC_VERSION=<version> in Dockerfile"

if [ "$target" != public ]; then
  realm_sha256="$(realm_checksum "$realm_file")"
fi

if [ "$target" != realm ]; then
  # The platform image is safe to distribute after the normal image scanning and release checks. It has no realm import.
  build_tag_args "$public_image" "$kc_version"
  docker buildx build --load \
    --platform linux/amd64 \
    --target public \
    --build-arg KC_VERSION="$kc_version" \
    "${IMAGE_TAG_ARGS[@]}" \
    .
fi

if [ "$target" != public ]; then
  # The realm-bearing image is intentionally a separate local tag. It is credential-bearing and must not be published
  # to a public registry.
  build_tag_args "$private_image" "$kc_version"
  docker buildx build --load \
    --platform linux/amd64 \
    --target realm \
    --secret "id=realm,src=$realm_file" \
    --build-arg KC_VERSION="$kc_version" \
    --build-arg REALM_SHA256="$realm_sha256" \
    "${IMAGE_TAG_ARGS[@]}" \
    .
fi
