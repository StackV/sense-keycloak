# SENSE Keycloak Image

This repository is a reference for building a Keycloak image with the SENSE login theme and an initial `StackV` realm
configuration already included. The reference stack combines Keycloak, PostgreSQL, and an optional Nginx TLS reverse
proxy. For direct use of the upstream Keycloak container, use the separate `docker-compose-native.yml` sample.

Kubernetes and production orchestration are maintained separately and are out of scope for this repository.

The defaults favor a reproducible example over production hardening. The stack is expected to run on a trusted network
behind a firewall or external reverse proxy. Read [SECURITY.md](SECURITY.md) before distributing an image or exposing
the services.

## Repository Layout

- `Dockerfile`: current optimized Keycloak image.
- `docker-compose.legacy.yml`: current reference deployment.
- `docker-compose-native.yml`: direct upstream-Keycloak Compose sample with optional realm import.
- `data/theme.jar`: prebuilt Keycloakify login theme.
- `data/StackV-realm.json`: ignored local realm input required for image builds.
- `nginx/`: optional TLS reverse-proxy configuration.
- `build.sh`: manual AMD64 build and Quay publication script.
- `scripts/build-local.sh`: non-publishing AMD64 build tagged with the Dockerfile's Keycloak version and `latest`.

## Prerequisites

- Docker with Buildx and Compose v2
- `jq` for realm validation
- A reviewed `StackV` realm export
- A certificate and key if using the bundled Nginx service

## Supply The Realm

Realm JSON files are intentionally excluded from Git because exports commonly contain credentials and private key
material. Obtain the approved realm export through your organization's secure channel and place it at:

```text
data/StackV-realm.json
```

Validate the input without displaying its values:

```sh
jq empty data/StackV-realm.json
jq -e '.realm == "StackV"' data/StackV-realm.json >/dev/null
```

See [Realm Lifecycle](docs/realm-lifecycle.md) for the supported export, review, rotation, and replacement procedure.

## Run Native Keycloak

`docker-compose-native.yml` runs `quay.io/keycloak/keycloak:26.7.3` directly, without the custom image or SENSE theme.
It includes the database, HTTP, management, proxy, health, cache, feature, cookie, and JVM settings needed by the
reference configuration. Its ports bind only to loopback by default.

Realm import is optional in this sample. To import `StackV`, place a reviewed file at:

```text
data/realm-import/StackV-realm.json
```

The sample mounts `data/realm-import/` read-only at `/opt/keycloak/data/import` and starts Keycloak with
`--import-realm`. Leave the directory empty to skip import, or set `KC_REALM_IMPORT_DIR` to use another local
directory. A realm JSON file must use Keycloak's `<realm>-realm.json` naming convention.

Run the native sample with suitable credentials:

```sh
export POSTGRESQL_PASSWORD='replace-me'
export KC_BOOTSTRAP_ADMIN_USERNAME='admin'
export KC_BOOTSTRAP_ADMIN_PASSWORD='replace-me-too'

docker compose -f docker-compose-native.yml up -d
```

Use `KEYCLOAK_IMAGE` to select a different explicit upstream tag. The default loopback mappings are `18080` for HTTP
and `19000` for management; override `NATIVE_KEYCLOAK_HTTP_PORT` or `NATIVE_KEYCLOAK_MANAGEMENT_PORT` if needed.

The native sample uses `postgres:17.6` and stores its data at the official image's
`/var/lib/postgresql/data` path. Do not reuse a Bitnami PostgreSQL volume with this stack; migrate any existing data
using a logical PostgreSQL dump and restore.

## Maintain The Realm

The realm JSON is an initialization input, not a declarative update mechanism. To capture a reviewed realm for future
image builds, use the Compose export helper during a maintenance window:

```sh
docker compose stop nginx keycloak
scripts/export-realm.sh --output-dir /secure/path/stackv-realm-export
```

The script requires a new absolute output directory, starts PostgreSQL if needed, exports `StackV` without users, and
validates the JSON without printing its contents. Review the artifact privately before replacing the ignored local
input:

```sh
install -m 600 \
  /secure/path/stackv-realm-export/StackV-realm.json \
  data/StackV-realm.json
```

Restart the reference services when maintenance is complete:

```sh
docker compose up -d
```

Every Keycloak node using the database must be stopped before the export. The script only checks the local Compose
service. For an existing realm, make and verify changes through the planned Keycloak administration process first; a
newly built image initializes only an empty database.

## Build Locally

Build the current local realm import without publishing:

```sh
scripts/build-local.sh

docker run --rm sense-keycloak:latest --version
```

The helper reads `KC_VERSION` from the Dockerfile, loads the image into the local Docker daemon, and applies both
`quay.io/virnao/sense-keycloak:<keycloak-version>` and `quay.io/virnao/sense-keycloak:latest`. `build.sh` deliberately
is not the local build command: it builds and pushes tags to `quay.io/virnao/sense-keycloak`. Run it only when
publishing is intended and registry authentication is already configured.

## Verify A Native Realm Import

Use the native sample to test a reviewed realm import with a fresh PostgreSQL volume. It binds Keycloak only to
`127.0.0.1` and uses intentionally insecure example credentials unless overridden. Place the realm input in
`data/realm-import/StackV-realm.json` first.

```sh
docker compose -f docker-compose-native.yml down --volumes --remove-orphans
docker compose -f docker-compose-native.yml up --wait

curl -fsS http://127.0.0.1:19000/health/ready
curl -fsS \
  http://127.0.0.1:18080/realms/StackV/.well-known/openid-configuration \
  | jq -e '
      if
        (.issuer | endswith("/realms/StackV")) and
        (.authorization_endpoint | type == "string") and
        (.token_endpoint | type == "string") and
        (.jwks_uri | type == "string")
      then
        {issuer, authorization_endpoint, token_endpoint, jwks_uri}
      else
        error("StackV OIDC discovery document is incomplete")
      end
    '

docker compose -f docker-compose-native.yml down --volumes --remove-orphans
```

`down --volumes` is safe for the named native sample project and is required before each run: realm import initializes only a
missing realm. Never use this command against a persistent deployment without an approved recovery plan.

## Run The Reference Stack

Compose uses intentionally insecure example credentials so a disposable reference environment can initialize without an
environment file. Override them for every persistent or shared deployment:

```sh
export POSTGRESQL_PASSWORD='replace-me'
export KC_BOOTSTRAP_ADMIN_USERNAME='admin'
export KC_BOOTSTRAP_ADMIN_PASSWORD='replace-me-too'

docker compose up -d
```

To run a locally built image instead of the published default:

```sh
SENSE_KEYCLOAK_IMAGE=sense-keycloak:latest docker compose up -d
```

The Nginx service expects these ignored local files:

```text
tls/tls.crt
tls/tls.key
```

Without them, start only Keycloak and PostgreSQL:

```sh
docker compose up -d keycloak
```

Reference ports are:

- `8080`: Keycloak HTTP
- `9000`: Keycloak management and health endpoints
- `8201` and `8543`: Nginx TLS listeners

Ports `8080` and `9000` intentionally remain reachable for trusted-network operation and diagnostics. Firewall or bind
them appropriately for the target environment.

## Verify Startup

Compose waits for PostgreSQL readiness before starting Keycloak and waits for Keycloak readiness before starting Nginx.

```sh
docker compose ps
curl -fsS http://localhost:9000/health/ready
curl -fsS \
  http://localhost:8080/realms/StackV/.well-known/openid-configuration \
  | jq '{issuer, authorization_endpoint, token_endpoint, jwks_uri}'
```

## Import Behavior

`start --import-realm` imports `StackV` only when the realm does not already exist. Editing the JSON or rebuilding the
custom image does not update a realm stored in an existing PostgreSQL volume. The same applies to changing a mounted
native realm input.

For a disposable environment, resetting the named volume causes the next startup to import the realm again. This
destroys the database and must never be done to a persistent environment without explicit approval and a recovery plan.

Changing `POSTGRESQL_PASSWORD` after PostgreSQL has initialized also does not change the existing database user's
password. Update it in PostgreSQL or recreate only a disposable volume.

## Publishing

`build.sh <keycloak-version>` builds `linux/amd64`, tags the image with the requested Keycloak version and the
repository default tag, and pushes all local tags for the Quay repository. Review local tags and authenticate before
use.

## Follow-Up Plan

The next highest-value additions are:

1. A non-publishing `verify.sh` for static checks and a local image build.
2. Lightweight CI for syntax checks, tracked-secret checks, and an image build.
3. Theme source, lockfile, provenance, and Keycloak compatibility guidance.
4. Pinned PostgreSQL and Nginx versions or digests with an update policy.
5. A release checklist covering scans, SBOMs, tags, rollback, and additional target platforms.
