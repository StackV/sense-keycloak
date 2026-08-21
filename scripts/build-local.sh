#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

[ -f data/StackV-realm.json ] || fail "realm input is required at data/StackV-realm.json"
command -v docker >/dev/null || fail "docker is required"
docker buildx version >/dev/null || fail "Docker Buildx is required"

kc_version=
while IFS= read -r line; do
  case "$line" in
    'ARG KC_VERSION='*)
      kc_version=${line#ARG KC_VERSION=}
      break
      ;;
  esac
done < Dockerfile

[ -n "$kc_version" ] || fail "Dockerfile must define ARG KC_VERSION=<version>"

docker buildx build --load \
  --platform linux/amd64 \
  --build-arg KC_VERSION="$kc_version" \
  -t "quay.io/virnao/sense-keycloak:$kc_version" \
  -t "quay.io/virnao/sense-keycloak:latest" \
  .
