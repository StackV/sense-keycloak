#!/usr/bin/env bash
# Shared by image helpers. Values are literal; never execute a local .env file.
load_image_env() {
  local env_file=$1 line key value
  [ -f "$env_file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    if [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*=(.*)$ ]]; then
      key=${BASH_REMATCH[2]}
      value=${BASH_REMATCH[3]}
      case "$key" in
        KC_VERSION|PUBLIC_IMAGE|PRIVATE_IMAGE) ;;
        *) continue ;;
      esac
      # Environment variables take precedence, including explicitly empty values.
      if declare -p "$key" >/dev/null 2>&1; then
        continue
      fi
      value="${value#"${value%%[![:space:]]*}"}"
      value="${value%"${value##*[![:space:]]}"}"
      case "$value" in
        \"*\") value=${value#\"}; value=${value%\"} ;;
        \'*\') value=${value#\'}; value=${value%\'} ;;
        *)
          # Unquoted comments must be separated from the value by whitespace.
          if [[ "$value" =~ ^(.*)[[:space:]]+#.*$ ]]; then
            value=${BASH_REMATCH[1]}
            value="${value%"${value##*[![:space:]]}"}"
          fi
          ;;
      esac
      export "$key=$value"
    fi
  done < "$env_file"
}

# Return only the digest; never print realm contents.
realm_checksum() {
  local checksum
  if checksum="$(shasum -a 256 "$1" 2>/dev/null)"; then
    :
  elif [ -x /usr/bin/shasum ] && checksum="$(/usr/bin/shasum -a 256 "$1" 2>/dev/null)"; then
    :
  elif command -v sha256sum >/dev/null && checksum="$(sha256sum "$1" 2>/dev/null)"; then
    :
  else
    printf '%s\n' 'error: a working shasum or sha256sum is required' >&2
    return 1
  fi
  printf '%s\n' "${checksum%% *}"
}

# Print the tags to apply for a Keycloak version: exact version, scoped floating major.minor and
# major tags for X.Y.Z releases, and latest.
image_tags() {
  local version=$1
  printf '%s\n' "$version"
  if [[ "$version" =~ ^([0-9]+)\.([0-9]+)\.[0-9]+$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
  printf '%s\n' 'latest'
}

# Populate IMAGE_TAG_ARGS with -t <repository>:<tag> flags for docker buildx build.
build_tag_args() {
  local repository=$1 version=$2 tag
  IMAGE_TAG_ARGS=()
  while IFS= read -r tag; do
    IMAGE_TAG_ARGS+=(-t "$repository:$tag")
  done < <(image_tags "$version")
}
