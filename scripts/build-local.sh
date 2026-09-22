#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

realm_file=data/StackV-realm.json
platform_image=${PLATFORM_IMAGE:-sense-keycloak-platform}
realm_image=${REALM_IMAGE:-sense-keycloak}

[ -f "$realm_file" ] || fail "realm input is required at $realm_file"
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

checksum=
if checksum="$(shasum -a 256 "$realm_file" 2>/dev/null)"; then
  :
elif [ -x /usr/bin/shasum ] && checksum="$(/usr/bin/shasum -a 256 "$realm_file" 2>/dev/null)"; then
  :
elif command -v sha256sum >/dev/null && checksum="$(sha256sum "$realm_file" 2>/dev/null)"; then
  :
else
  fail "a working shasum or sha256sum is required"
fi
realm_sha256=${checksum%% *}

# The platform image is safe to distribute after the normal image scanning and release checks. It has no realm import.
docker buildx build --load \
  --platform linux/amd64 \
  --target public \
  --build-arg KC_VERSION="$kc_version" \
  -t "$platform_image:$kc_version" \
  -t "$platform_image:latest" \
  .

# The realm-bearing image is intentionally a separate local tag. It is credential-bearing and must not be published
# to a public registry.
docker buildx build --load \
  --platform linux/amd64 \
  --target realm \
  --secret "id=realm,src=$realm_file" \
  --build-arg KC_VERSION="$kc_version" \
  --build-arg REALM_SHA256="$realm_sha256" \
  -t "$realm_image:$kc_version" \
  -t "$realm_image:latest" \
  .
