#!/usr/bin/env bash
# Bump or verify the pinned upstream Keycloak version. Used by the keycloak-update skill and the
# keycloak-release-watch GitHub workflow. Never builds or publishes images.
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

usage() {
  printf '%s\n' 'Usage: scripts/bump-keycloak.sh <new-version>   rewrite every pinned reference to <new-version>'
  printf '%s\n' '       scripts/bump-keycloak.sh --check           verify every pinned reference matches the Dockerfile'
  printf '%s\n' '       scripts/bump-keycloak.sh --current         print the version pinned in the Dockerfile'
}

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

# Files whose version strings always track the pinned release. Other files (for example SECURITY.md) may mention a
# version as a historical fact and must be reviewed by hand instead of rewritten.
pinned_files=(Dockerfile docker-compose.yml README.md AGENTS.md .env.example)

current_version() {
  local line
  while IFS= read -r line; do
    case "$line" in
      'ARG KC_VERSION='*) printf '%s\n' "${line#ARG KC_VERSION=}"; return 0 ;;
    esac
  done < Dockerfile
  fail "ARG KC_VERSION=<version> not found in Dockerfile"
}

is_version() {
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

# Each file must reference the pinned version at least once. README and AGENTS carry examples; the rest pin it.
check() {
  local version=$1 file status=0
  for file in "${pinned_files[@]}"; do
    if ! grep -qF -- "$version" "$file"; then
      printf '%s\n' "error: $file does not reference $version" >&2
      status=1
    fi
  done
  grep -qxF "ARG KC_VERSION=$version" Dockerfile || { printf '%s\n' 'error: Dockerfile ARG mismatch' >&2; status=1; }
  grep -qF "quay.io/keycloak/keycloak:$version}" docker-compose.yml \
    || { printf '%s\n' 'error: docker-compose.yml default image mismatch' >&2; status=1; }
  [ "$status" -eq 0 ] && printf '%s\n' "pinned references agree on $version"
  return "$status"
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --current) current_version; exit 0 ;;
  --check) check "$(current_version)"; exit ;;
  '') usage >&2; exit 2 ;;
esac
[ "$#" -eq 1 ] || fail "expected exactly one version"

new=$1
old="$(current_version)"
is_version "$new" || fail "not a release version: $new"
is_version "$old" || fail "unexpected Dockerfile version: $old"

if [ "$new" = "$old" ]; then
  printf '%s\n' "already pinned to $new"
  exit 0
fi
newest="$(printf '%s\n%s\n' "$old" "$new" | sort -V | tail -n 1)"
[ "$newest" = "$new" ] || fail "$new is older than the pinned $old"

check "$old" >/dev/null || fail "pinned references disagree before the bump; run --check"

# Versions are digits and dots only, so escaping the dots makes a literal pattern. A temp file plus cat keeps file
# modes and works with both BSD and GNU sed.
old_pattern=${old//./\\.}
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
for file in "${pinned_files[@]}"; do
  sed "s/$old_pattern/$new/g" "$file" > "$tmp"
  cat "$tmp" > "$file"
done
check "$new"

# Report the bump size so callers can apply the minor/major review rule.
IFS=. read -r old_major old_minor _ <<< "$old"
IFS=. read -r new_major new_minor _ <<< "$new"
if [ "$old_major" != "$new_major" ]; then
  kind=major
elif [ "$old_minor" != "$new_minor" ]; then
  kind=minor
else
  kind=patch
fi
printf '%s\n' "bumped $old -> $new ($kind)"

leftover="$(grep -rnF --exclude-dir=.git --exclude-dir=.claude --exclude-dir=.idea --exclude-dir=data -- "$old" . || true)"
if [ -n "$leftover" ]; then
  printf '%s\n' "review remaining mentions of $old (not rewritten automatically):"
  printf '%s\n' "$leftover"
fi
