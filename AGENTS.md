# Repository Guidance

## Purpose

This repository is a reference for building a realm-free SENSE Keycloak platform image with a login theme and, when
needed, a separate private realm image. It is deployment and configuration material, not application source.

Keep runtime guidance basic. Kubernetes and other production orchestration are maintained in separate repositories and
are out of scope here.

The image is intended to run on a trusted network behind a firewall or reverse proxy. Do not silently reinterpret the
example Compose stack as an Internet-facing production deployment.

## Canonical Files

- `Dockerfile` defines a realm-free `public` image target and a credential-bearing `realm` image target.
- `docker-compose.yml` is the current direct-upstream Keycloak and PostgreSQL sample stack.
- `data/theme.jar` is the prebuilt login theme.
- `data/StackV-realm.json` is the local realm input required only by the `realm` target. It is intentionally ignored by
  Git, excluded from the Docker build context, and not present in a clean clone.
- `data/realm-import/` is the optional realm-import directory for the Compose sample.
- `scripts/export-realm.sh` is the Compose reference helper for maintenance/live realm export.
- `scripts/build-local.sh` builds the public image by default; `realm` and `all` explicitly include the local realm.
- `scripts/publish-public.sh` and `scripts/publish-realm.sh` publish images to explicitly configured repositories.
- `scripts/release.sh` publishes both images using those helpers.
- `scripts/bump-keycloak.sh` rewrites (`<version>`) or verifies (`--check`) every pinned upstream Keycloak version.
- `scripts/kc-security-fixes.sh` lists upstream CVE fixes between two Keycloak releases; the release watcher and
  deployment repositories use it.
- `.github/workflows/validate.yml` runs non-publishing static, image, and runtime checks; it never sees the realm.
- `.github/workflows/keycloak-release-watch.yml` opens a `kc-bump/<version>` PR for new upstream releases, labeled
  `security` when the upstream release notes list CVE fixes.
- `.github/workflows/image-scan.yml` scans the public image daily and tracks fixable high/critical findings in one
  `image-scan` issue.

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
- The realm-free `public` target must not contain the realm import or receive its contents in the normal build context.
- The `realm` target must receive its import through a BuildKit secret and retain it at
  `/opt/keycloak/data/import/StackV-realm.json`.
- Keycloak build-time options must be set before `kc.sh build`.
- Keep the theme at `/opt/keycloak/providers/stackv-theme.jar`.
- Keep the startup realm at
  `/opt/keycloak/data/import/StackV-realm.json`.
- Keep the Compose realm-import mount at `/opt/keycloak/data/import` and read-only.
- Keep the Compose sample on an explicit upstream Keycloak version.
- Startup import initializes a missing realm only. It does not reconcile an existing realm in the persistent database.
- Preserve the trusted-network assumption unless a task explicitly hardens the deployment model.

## Safe Workflow

Do not run `scripts/publish-public.sh`, `scripts/publish-realm.sh`, or `scripts/release.sh` without explicit
authorization.

Use a local build for validation:

```sh
docker buildx build --load \
  --platform linux/amd64 \
  --target public \
  --build-arg KC_VERSION=26.8.4 \
  -t sense-keycloak:verify .
docker run --rm sense-keycloak:verify --version
```

Run the static checks relevant to a change:

```sh
bash -n scripts/*.sh
scripts/bump-keycloak.sh --check
docker compose config --quiet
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
