#!/usr/bin/env bash
set -euo pipefail

realm=StackV
output_dir=

usage() {
  cat <<'EOF'
Usage: scripts/export-realm.sh --output-dir /absolute/private/path [--realm StackV]

Export a realm from the local Compose PostgreSQL database into a new private
directory. Run it only during a maintenance window after every Keycloak node
using the database has stopped. The script exports no users.
EOF
}

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --output-dir)
      [ "$#" -ge 2 ] || fail "--output-dir requires a value"
      output_dir=$2
      shift 2
      ;;
    --realm)
      [ "$#" -ge 2 ] || fail "--realm requires a value"
      realm=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      fail "unknown argument: $1"
      ;;
  esac
done

[ -n "$output_dir" ] || fail "--output-dir is required"
case "$output_dir" in
  /*) ;;
  *) fail "--output-dir must be an absolute path" ;;
esac

[ ! -e "$output_dir" ] || fail "output directory already exists: $output_dir"
[ -d "$(dirname "$output_dir")" ] || fail "output parent does not exist"
command -v docker >/dev/null || fail "docker is required"
command -v jq >/dev/null || fail "jq is required"
docker compose version >/dev/null || fail "Docker Compose v2 is required"
[ -n "${KEYCLOAK_IMAGE:-}" ] || fail "set KEYCLOAK_IMAGE to the approved Keycloak image before exporting"

if docker compose ps --status running --services | grep -Fxq keycloak; then
  fail "the local keycloak service is running; stop all Keycloak nodes before export"
fi

umask 077
mkdir "$output_dir"
export_complete=false

cleanup() {
  if [ "$export_complete" = false ]; then
    rm -rf "$output_dir"
  fi
}

trap cleanup EXIT

docker compose up -d --wait postgresql
docker compose run --rm --no-deps \
  --user "$(id -u):$(id -g)" \
  --entrypoint /opt/keycloak/bin/kc.sh \
  --volume "$output_dir:/export" \
  keycloak \
  export --optimized --verbose \
  --realm "$realm" \
  --dir /export \
  --users skip

export_file="$output_dir/${realm}-realm.json"
[ -f "$export_file" ] || fail "expected export was not created: $export_file"
jq empty "$export_file"
jq -e --arg realm "$realm" '.realm == $realm' "$export_file" >/dev/null
chmod 600 "$export_file"
export_complete=true
trap - EXIT

printf '%s\n' "Export created at $export_file"
printf '%s\n' "Review it privately before replacing data/${realm}-realm.json."
