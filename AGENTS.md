# Repository Guidance

## Purpose

This repository is a reference for building SENSE Keycloak images that already contain a login theme and an initial
realm configuration. It is deployment and configuration material, not application source.

Keep runtime guidance basic. Kubernetes and other production orchestration are maintained in separate repositories and
are out of scope here.

The image is intended to run on a trusted network behind a firewall or reverse proxy. Do not silently reinterpret the
example Compose stack as an Internet-facing production deployment.

## Canonical Files

- `Dockerfile` is the current Keycloak image definition.
- `docker-compose.legacy.yml` is the current reference stack.
- `docker-compose-native.yml` is the direct upstream-Keycloak sample stack.
- `data/theme.jar` is the prebuilt login theme.
- `data/StackV-realm.json` is the local realm input required by the build. It is intentionally ignored by Git and is not
  present in a clean clone.
- `data/realm-import/` is the optional realm-import directory for the native sample.
- `scripts/export-realm.sh` is the Compose reference helper for maintenance- window realm export.
- `nginx/` contains the reference TLS reverse-proxy configuration.

## Sensitive Inputs

Realm exports can contain client secrets, identity-provider credentials, private signing keys, users, and credential
hashes.

- Never force-add realm exports, user exports, credentials, private keys, certificates, keystores, or local override
  files.
- Never print secret values while inspecting JSON. Query field names, counts, or redacted projections instead.
- Treat any built image containing a realm export as credential-bearing.
- Keep temporary exports outside the repository and remove them after use.
- Follow `docs/realm-lifecycle.md` before replacing the local realm input.

## Image Invariants

- Builder and runtime stages must use the same explicit Keycloak version.
- Keycloak build-time options must be set before `kc.sh build`.
- Keep the theme at `/opt/keycloak/providers/stackv-theme.jar`.
- Keep the startup realm at
  `/opt/keycloak/data/import/StackV-realm.json`.
- Keep the native realm-import mount at `/opt/keycloak/data/import` and read-only.
- Keep the native sample on an explicit upstream Keycloak version.
- Startup import initializes a missing realm only. It does not reconcile an existing realm in the persistent database.
- Preserve the trusted-network assumption unless a task explicitly hardens the deployment model.

## Safe Workflow

Do not run `build.sh` without explicit authorization. It publishes repository tags to Quay and is not a local
verification script.

Use a local build for validation:

```sh
docker buildx build --load \
  --platform linux/amd64 \
  --build-arg KC_VERSION=26.6.1 \
  -t sense-keycloak:verify .
docker run --rm sense-keycloak:verify --version
```

Run the static checks relevant to a change:

```sh
bash -n build.sh scripts/export-realm.sh
docker compose config --quiet
docker compose -f docker-compose-native.yml config --quiet
jq empty data/*.json
unzip -tq data/theme.jar
git diff --check
```

For runtime changes, test with a fresh disposable Compose volume and verify PostgreSQL health, Keycloak readiness, and
StackV OIDC discovery. Never delete a persistent volume unless the user explicitly approves it.

## Change Conventions

- Prefer small, focused changes.
- Preserve unrelated worktree changes.
- Do not commit, push, publish images, or rotate credentials unless explicitly requested.
- Recent commits use short imperative subjects with prefixes such as `ci:` and
  `refactor:`. Follow that style when a commit is requested.
- Update `README.md`, `SECURITY.md`, or the realm lifecycle runbook when a change alters an operator-visible assumption.
