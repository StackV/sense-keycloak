#!/usr/bin/env bash
# List the CVE fixes upstream Keycloak ships between two releases, with GitHub Advisory severity. Used by the
# keycloak-release-watch workflow and by deployment repositories that compare a deployed version with upstream.
# Read-only: it calls the GitHub API through an authenticated `gh` and changes nothing.
set -euo pipefail

fail() {
  printf '%s\n' "error: $*" >&2
  exit 1
}

usage() {
  printf '%s\n' 'Usage: scripts/kc-security-fixes.sh <from> [<to>]   TSV of fixes in releases after <from>, up to <to>'
  printf '%s\n' '       scripts/kc-security-fixes.sh --markdown      render that TSV from stdin as a Markdown list'
  printf '%s\n' ''
  printf '%s\n' '<to> defaults to the latest upstream release. TSV columns: version, CVE, severity, description.'
  printf '%s\n' 'Severity is critical, high, unknown, medium, or low, and rows are sorted in that order. "unknown"'
  printf '%s\n' 'means no GitHub advisory is published yet, which is common for days after disclosure.'
}

is_version() {
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

# Upstream release notes are HTML with one <li> per resolved issue under <h3>Security fixes</h3>. Fall back to the
# whole body if that heading ever changes, so a format change over-reports instead of going silent.
release_items() {
  local body section
  body="$(gh api "repos/keycloak/keycloak/releases/tags/$1" --jq .body 2>/dev/null || true)"
  section="$(awk '/<h3>Security fixes<\/h3>/ { f = 1; next } f && /<h[1-3][ >]/ { exit } f' <<< "$body")"
  [ -n "$section" ] || section="$body"
  # shellcheck disable=SC2016 # the backticks are literal Markdown
  tr '\n' ' ' <<< "$section" | sed 's#</li>#\n#g' \
    | sed -E 's#<code>([^<]*)</code>#`\1`#g; s/<[^>]+>//g; s/&amp;/\&/g; s/&lt;/</g; s/&gt;/>/g' \
    | sed -E 's/&quot;/"/g; s/&#39;/'"'"'/g; s/[[:space:]]+/ /g; s/^ //; s/ $//' \
    | grep -E 'CVE-[0-9]{4}-[0-9]+' || true
}

list_fixes() {
  local from=$1 to=${2:-} releases versions v item cve sev
  releases="$(gh api --paginate repos/keycloak/keycloak/releases --jq '.[] | select(.prerelease | not) | .tag_name' \
    | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -uV)" || fail "could not list upstream releases (is gh authenticated?)"
  [ -n "$to" ] || to="$(tail -n 1 <<< "$releases")"
  is_version "$to" || fail "not a release version: $to"
  # Every release after <from>, up to and including <to>, across all upstream release lines.
  versions="$({ printf '%s\n' "$releases"; printf '%s\n%s\n' "$from" "$to"; } | sort -uV \
    | awk -v f="$from" -v t="$to" '$0 == f { on = 1; next } on { print } $0 == t { exit }')"
  [ -n "$versions" ] || return 0
  while read -r v; do
    while read -r item; do
      grep -oE 'CVE-[0-9]{4}-[0-9]+' <<< "$item" | sort -u | while read -r cve; do
        sev="$(gh api "advisories?cve_id=$cve" --jq '.[0].severity // "unknown"' 2>/dev/null || true)"
        printf '%s\t%s\t%s\t%s\n' "$v" "$cve" "${sev:-unknown}" "$item"
      done
    done < <(release_items "$v")
  done <<< "$versions" \
    | awk -F'\t' '!seen[$2]++' \
    | awk -F'\t' 'BEGIN { r["critical"] = 0; r["high"] = 1; r["unknown"] = 2; r["medium"] = 3; r["low"] = 4 }
        { print (($3 in r) ? r[$3] : 2) "\t" $0 }' \
    | sort -t "$(printf '\t')" -k1,1n -k2,2V -k3,3V | cut -f2-
}

# Prefix upstream issue numbers so they link to keycloak/keycloak from any repository.
render_markdown() {
  awk -F'\t' 'NF >= 4 { printf "- **%s** (%s): %s\n", $3, $1, $4 }' \
    | sed -E 's/(^|[ (])#([0-9]+)/\1keycloak\/keycloak#\2/g'
}

case "${1:-}" in
  -h | --help) usage ;;
  --markdown) [ $# -eq 1 ] || { usage >&2; exit 2; }; render_markdown ;;
  '') usage >&2; exit 2 ;;
  *)
    [ $# -le 2 ] || { usage >&2; exit 2; }
    is_version "$1" || fail "not a release version: $1"
    command -v gh >/dev/null || fail "gh is required"
    list_fixes "$@"
    ;;
esac
