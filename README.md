# SENSE Keycloak Image

This repository is a reference for building a realm-free Keycloak platform image with the SENSE login theme and, when
needed, a separate private image with an initial `StackV` realm configuration. The Compose sample runs Keycloak and
PostgreSQL with an optional realm import.

Kubernetes and production orchestration are maintained separately and are out of scope for this repository.

For a collaborator who receives a realm export and needs to run it on their own infrastructure, start with
[Running the StackV Realm Outside the SENSE Image](docs/collaborator-deployment.md). It documents the portable Docker
Compose configuration first and the equivalent Kubernetes settings second.

The defaults favor a reproducible example over production hardening. The stack is expected to run on a trusted network
behind a firewall or external reverse proxy. Read [SECURITY.md](SECURITY.md) before distributing an image or exposing
the services.

## Repository Layout

- `Dockerfile`: optimized Keycloak image with a realm-free `public` target and a credential-bearing `realm` target.
- `docker-compose.yml`: direct upstream-Keycloak Compose sample with optional realm import.
- `data/theme.jar`: prebuilt Keycloakify login theme.
- `data/StackV-realm.json`: ignored local realm input required only for the private realm image target.
- `scripts/build-local.sh`: non-publishing AMD64 build; defaults to the realm-free public target.
- `scripts/publish-public.sh`: explicit public-registry publication script for the realm-free platform image.
- `scripts/publish-realm.sh`: explicit private-registry publication script for the credential-bearing realm target.
- `scripts/release.sh`: build and publish both images after checking both sets of inputs.
- `scripts/bump-keycloak.sh`: rewrite or verify every pinned upstream Keycloak version reference.
- `scripts/kc-security-fixes.sh`: list upstream CVE fixes, with GitHub Advisory severity, between two Keycloak releases.
- `.github/workflows/`: non-publishing validation, the upstream release watcher, and the daily image scan.

## Prerequisites

- Docker with Buildx and Compose v2
- `jq` for realm validation
- A reviewed `StackV` realm export for private realm builds and releases

## Supply The Realm

Realm JSON files are intentionally excluded from Git because exports commonly contain credentials and private key
material. Get the approved realm export through your organization's secure channel and place it at for private
realm-image builds:

```text
data/StackV-realm.json
```

Validate the input without displaying its values:

```sh
jq empty data/StackV-realm.json
jq -e '.realm == "StackV"' data/StackV-realm.json >/dev/null
```

See [Realm Lifecycle](docs/realm-lifecycle.md) for the supported export, review, rotation, and replacement procedure.

## Run the Compose Sample

`docker-compose.yml` runs `quay.io/keycloak/keycloak:26.8.4` directly by default. Set `KEYCLOAK_IMAGE` to the
published realm-free SENSE platform image at the same Keycloak version to include the custom theme without distributing
a realm-bearing image.
It includes the database, HTTP, management, proxy, health, cache, feature, cookie, and JVM settings needed by the
reference configuration. Its ports bind only to loopback by default.

Realm import is optional in this sample. To import `StackV`, place a reviewed file at:

```text
data/realm-import/StackV-realm.json
```

The sample mounts `data/realm-import/` read-only at `/opt/keycloak/data/import` and starts Keycloak with
`--import-realm`. Leave the directory empty to skip import, or set `KC_REALM_IMPORT_DIR` to use another local
directory. A realm JSON file must use Keycloak's `<realm>-realm.json` naming convention.

Run the sample with suitable credentials:

```sh
export POSTGRESQL_PASSWORD='replace-me'
export KC_BOOTSTRAP_ADMIN_USERNAME='admin'
export KC_BOOTSTRAP_ADMIN_PASSWORD='replace-me-too'

docker compose up -d
```

Use `KEYCLOAK_IMAGE` to select an approved explicit image tag or digest. The default loopback mappings are `18080` for
HTTP and `19000` for management; override `KEYCLOAK_HTTP_PORT` or `KEYCLOAK_MANAGEMENT_PORT` if needed.

The sample uses `postgres:17.6` and stores its data at the official image's
`/var/lib/postgresql/data` path. Do not reuse a Bitnami PostgreSQL volume with this stack; migrate any existing data
using a logical PostgreSQL dump and restore.

## Maintain The Realm

The realm JSON is an initialization input, not a declarative update mechanism. To capture a reviewed realm for future
private image builds, use the Compose export helper during a maintenance window. Ensure `KEYCLOAK_IMAGE` is set to the
approved image at the matching Keycloak version before running any of these Compose commands:

```sh
docker compose stop keycloak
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

Restart the Compose services when maintenance is complete:

```sh
docker compose up -d
```

Every Keycloak node using the database must be stopped before the export. The script only checks the local Compose
service. For an existing realm, make and verify changes through the planned Keycloak administration process first; a
newly built image initializes only an empty database.

## Configure Image Helpers

Copy the example once, then edit the image repositories in your local `.env`:

```sh
cp .env.example .env
```

The image helpers read `KC_VERSION`, `PUBLIC_IMAGE`, and `PRIVATE_IMAGE` from the repository's `.env`, even when invoked
from another directory.

## Build Locally

Build the realm-free platform image without publishing or requiring a realm file:

```sh
scripts/build-local.sh

docker run --rm sense-keycloak-platform:latest --version
```

Select the credential-bearing realm image explicitly, or build both images:

```sh
scripts/build-local.sh realm
scripts/build-local.sh all
```

The helper resolves the Keycloak version as described above and loads the selected images into the local Docker daemon
with the exact version, scoped floating `<major>.<minor>` and `<major>` tags (for `X.Y.Z` releases), and `latest`. By
default, `sense-keycloak-platform` contains the optimized Keycloak configuration and SENSE theme, but no realm export;
`sense-keycloak` additionally contains the local realm import. The second image is credential-bearing and must remain
private.

`realm` and `all` require the local realm input. The default used to build both images; use `all` to retain that
behavior. `PUBLIC_IMAGE` and `PRIVATE_IMAGE` select the repositories for both local builds and publishing; local builds
fall back to `sense-keycloak-platform` and `sense-keycloak` when unset. When configured, use those repository names in
the `docker run` commands above. Remove the former `PLATFORM_IMAGE` and `REALM_IMAGE` entries from existing `.env`
files.

The realm is passed to the private Docker target as a BuildKit secret and is excluded from the normal build context.
Its SHA-256 digest is passed only to invalidate the private layer's cache when the realm changes. Neither the realm
contents nor its path are present in the public image.

## Verify a Sample Realm Import

Use the Compose sample to test a reviewed realm import with a fresh PostgreSQL volume. It binds Keycloak only to
`127.0.0.1` and uses intentionally insecure example credentials unless overridden. Place the realm input in
`data/realm-import/StackV-realm.json` first.

```sh
docker compose down --volumes --remove-orphans
docker compose up --wait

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

docker compose down --volumes --remove-orphans
```

`down --volumes` is safe for the named sample project and is required before each run: realm import initializes only a
missing realm. Never use this command against a persistent deployment without an approved recovery plan.

## Import Behavior

`start --import-realm` imports `StackV` only when the realm does not already exist. Editing the JSON or rebuilding the
private realm image does not update a realm stored in an existing PostgreSQL volume. The same applies to changing a
mounted sample realm input.

For a disposable environment, resetting the named volume causes the next startup to import the realm again. This
destroys the database and must never be done to a persistent environment without explicit approval and a recovery plan.

Changing `POSTGRESQL_PASSWORD` after PostgreSQL has initialized also does not change the existing database user's
password. Update it in PostgreSQL or recreate only a disposable volume.

## Update Keycloak

The pinned upstream version lives in `Dockerfile` (`ARG KC_VERSION`) and is mirrored in `docker-compose.yml`, this
README, `AGENTS.md`, and `.env.example`. Change all of them together:

```sh
scripts/bump-keycloak.sh 26.8.4   # rewrite the pinned references and list other mentions for review
scripts/bump-keycloak.sh --check  # confirm the pinned references agree
```

Keycloak ships breaking changes in patch releases too. Before merging a bump, read the upstream migration notes for
every version in range, import the StackV realm into a disposable instance of the new version, and confirm the
`StackV` client-credentials Admin API path still works. The `keycloak-update` Claude Code skill
(`.claude/skills/keycloak-update/SKILL.md`) sequences these steps and the later publication.

## Continuous Integration

- `.github/workflows/validate.yml` runs on pull requests and pushes to `main`: shell syntax, pinned-version
  agreement, Compose config, theme archive, a check that no realm JSON is tracked, a realm-free `public` image build
  with a version and mitigation smoke test, and a disposable Compose runtime check against the `master` realm.
- `.github/workflows/keycloak-release-watch.yml` runs every six hours, or on demand with an optional version. When
  upstream has a newer release, it opens a `kc-bump/<version>` pull request containing the bump and the upstream
  migration-note headings, then dispatches `validate` on that branch. When the upstream release notes list CVE fixes,
  the pull request lists them by GitHub Advisory severity, gets the `security` label, and says how many are critical or
  high in its title. It requires the repository setting "Allow GitHub Actions to create and approve pull requests".
- `.github/workflows/image-scan.yml` runs daily, or on demand with an optional version. It builds the realm-free
  `public` image and scans it with Trivy for fixable high and critical vulnerabilities in OS packages, the JDK, and
  Java libraries. For the pinned version it keeps one open `image-scan` issue: created on first findings, commented on
  when they change, and closed when they clear. Other versions are reported in the run summary only.
- `.github/dependabot.yml` keeps the SHA-pinned actions current; GitHub CodeQL default setup scans the workflows.

CI never receives the private realm and never publishes images. The StackV import, the Admin API check, and
publication stay local steps.

## Publishing

Publish the realm-free platform image only by providing an explicit public repository. The script builds the `public`
target for `linux/amd64`, then pushes the requested Keycloak version, its scoped floating `<major>.<minor>` and
`<major>` tags (for `X.Y.Z` releases), and `latest`:

```sh
PUBLIC_IMAGE=quay.io/your-organization/sense-keycloak-platform \
  scripts/publish-public.sh 26.8.4
```

It contains the SENSE theme and optimized configuration, but no realm import. Scan it and use an approved immutable
digest in deployments as part of the normal release process.

Publish the realm-bearing image only to an access-controlled repository:

```sh
PRIVATE_IMAGE=registry.example.internal/sense-keycloak-realm \
  scripts/publish-realm.sh 26.8.4
```

Both publication scripts push the Keycloak version, its scoped floating `<major>.<minor>` and `<major>` tags (for
`X.Y.Z` releases), and `latest`. `publish-public.sh` deliberately cannot publish a realm image; the private script
requires an explicit `PRIVATE_IMAGE` and a local realm file. The former root `build.sh` has been removed; use
`scripts/publish-public.sh` instead.

With `KC_VERSION` and the image repositories configured in `.env`, the publishing commands are simply:

```sh
scripts/publish-public.sh
scripts/publish-realm.sh
```

To release both images in one command, configure distinct `PUBLIC_IMAGE` and `PRIVATE_IMAGE` repositories and
`KC_VERSION` in `.env`, then run:

```sh
scripts/release.sh
# Or explicitly select the version:
scripts/release.sh 26.8.4
```

The release helper checks both repository settings, the version, and the local realm input before publishing. It
publishes the public image first, then the private realm image, and stops on any failure. Publication is not atomic:
if the private build or push fails, the public tags may already have been updated. Both repositories receive the
version, `<major>.<minor>`, `<major>`, and `latest` tags. The private repository must remain access-controlled.

Do not make a repository or tag public if it has ever contained a realm export, even if a mutable tag is later replaced
with the realm-free image. Use a new public repository or tag namespace after confirming its registry history is clean.
If an export was ever publicly accessible, treat its credentials and private keys as disclosed and rotate them before
publication.

## Follow-Up Plan

The next highest-value additions are:

1. A non-publishing `verify.sh` for static checks and a local image build.
2. Theme source, lockfile, provenance, and Keycloak compatibility guidance.
3. Pinned PostgreSQL image digests with an update policy.
4. A release checklist covering scans, SBOMs, tags, rollback, and additional target platforms.
