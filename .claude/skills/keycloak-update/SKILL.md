---
name: keycloak-update
description: Bump this repository to a new upstream Keycloak release (e.g. "Keycloak 26.8.2 is released", "update KC", "bump Keycloak version"). Updates every pinned version reference, validates the upstream tag, runs static checks, builds and smoke-tests the public image, and optionally runs a disposable Compose runtime check. Never publishes images.
---

# Keycloak Version Update

Use this when a new upstream Keycloak release should become the repository's pinned version. Follow `AGENTS.md`
throughout; this skill only sequences it.

Inputs: `NEW` (target version, e.g. `26.8.2`). Derive `OLD` from `ARG KC_VERSION=` in `Dockerfile`.

## 1. Pre-flight

1. Review what changed between `OLD` and `NEW`. Read both sources, for patch releases too:
    - The GitHub release page for `NEW` (`https://github.com/keycloak/keycloak/releases/tag/$NEW`) and for every
      release skipped between `OLD` and `NEW`. The docs release-notes index covers minors only.
    - Each "Migrating to X" section of `https://www.keycloak.org/docs/$NEW/upgrading/` for every version after `OLD`
      up to and including `NEW`. Keycloak regularly ships breaking changes in patch releases, and many 26.x patch
      sections have a "Breaking changes" subsection. The release page does not label them. For example, the 26.8.2
      Admin REST API audience check appeared there only as the security fix "Admin API missing audience check".

   Flag anything touching:
    - build options (`kc.sh build`), login themes, `--import-realm`, health/metrics endpoints, PostgreSQL, or feature
      flags we enable in `docker-compose.yml` (`--features=...`);
    - how SENSE-O uses Keycloak: the Admin REST API, token claims (`aud`, `scope`), client scopes, service accounts,
      client credentials, and token introspection;
    - notable CVE fixes. These justify the bump in the hand-off, but treat a fix named like "missing … check" or
      "… validation" as new enforcement that can reject requests that used to work, and read its migration note.

   If the jump is minor or major, or any "Migrating to X" section in range has a "Breaking changes" subsection, stop
   and summarize the risks to the user before editing.
2. Confirm the upstream tag exists:
   `docker manifest inspect quay.io/keycloak/keycloak:$NEW >/dev/null && echo TAG_OK`
3. Isolate the work (worktree or branch); do not edit `main` directly.

## 2. Bump every reference

Find all pinned references rather than trusting a fixed file list:

```sh
grep -rn "$OLD" --exclude-dir=.git --exclude-dir=.claude --exclude-dir=data .
```

Expected locations (as of 26.8.x): `Dockerfile` (`ARG KC_VERSION`), `docker-compose.yml` (default `KEYCLOAK_IMAGE`),
`README.md` (Compose default + publish/release examples), `AGENTS.md` (verify build arg), `.env.example`.
Replace with `sed -i '' "s/${OLD//./\\.}/$NEW/g" <files>` (BSD sed) or edit by hand, then re-run the grep for `OLD`
and confirm no stale hits remain. Builder and runtime stages must keep sharing the single `KC_VERSION` arg.

If upstream changed something operator-visible, update `README.md`, `SECURITY.md`, or `docs/` in the same change.

## 3. Static checks

Run each as a separate command:

```sh
bash -n scripts/*.sh
docker compose config --quiet
unzip -tq data/theme.jar
git diff --check
```

`jq empty data/*.json` applies only when a local realm JSON is present; a clean clone has none.

## 4. Build and smoke-test the public image

```sh
docker buildx build --load --platform linux/amd64 --target public \
  --build-arg KC_VERSION=$NEW -t sense-keycloak:verify .
docker run --rm sense-keycloak:verify --version   # must print Keycloak $NEW
docker run --rm --entrypoint java sense-keycloak:verify -version   # report the bundled JDK
```

The Dockerfile and Compose currently set `JDK_JAVA_OPTIONS=-XX:-UseBASE64Intrinsics` as a Java4Shell mitigation. Keep
it. Report the bundled JDK version so the user can decide, per `SECURITY.md`, whether the mitigation can be retired.

Build the `realm` target only if the user asks and `data/StackV-realm.json` exists locally; that image is
credential-bearing and must not be pushed or shared.

## 5. Runtime check (recommended; ask before running if the user is not present)

Use a disposable project name so no persistent volume is touched:

```sh
docker ps --format '{{.Names}} {{.Ports}}'          # confirm 18080/19000 are free
docker compose -p kc-update-verify up -d --wait --wait-timeout 240
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:19000/health/ready   # expect 200
# StackV realm mounted in data/realm-import/ -> check /realms/StackV/.well-known/openid-configuration
# none mounted (clean clone) -> check /realms/master/... instead and say so in the report
curl -s http://127.0.0.1:18080/realms/master/.well-known/openid-configuration | jq -r .issuer
docker compose -p kc-update-verify logs keycloak | grep -iE 'error|warn'   # compare against known deprecations
```

Known baseline warnings (26.8.x): deprecated `admin-fine-grained-authz:v1` (we enable it), default-enabled
`token-exchange:v1` etc., `shouldAttachRoute` deprecation, an OpenTelemetry usage notice. Report anything new.

### Admin API check (StackV realm mounted only)

SENSE-O calls the Admin REST API with a `StackV` client-credentials token. Health and discovery checks do not exercise
that path, so a release can pass them and still break SENSE-O. That is how the 26.8.2 audience check was missed. This
check replays the `StackV` steps of `docs/post-initialization-checklist.md` in the disposable instance, then makes
SENSE-O's call. It prints claims and status codes, never secrets. If `.env` overrides the bootstrap administrator, load
it first with `set -a; . ./.env; set +a`.

```sh
KC=http://127.0.0.1:18080 R=StackV
AT=$(curl -s --data-urlencode grant_type=password --data-urlencode client_id=admin-cli \
  --data-urlencode username="${KC_BOOTSTRAP_ADMIN_USERNAME:-tempadmin}" \
  --data-urlencode password="${KC_BOOTSTRAP_ADMIN_PASSWORD:-exampleadminpass}" \
  "$KC/realms/master/protocol/openid-connect/token" | jq -r .access_token)
H="Authorization: Bearer $AT"
CID=$(curl -s -H "$H" "$KC/admin/realms/$R/clients?clientId=StackV" | jq -r '.[0].id')
RM=$(curl -s -H "$H" "$KC/admin/realms/$R/clients?clientId=realm-management" | jq -r '.[0].id')
SAU=$(curl -s -H "$H" "$KC/admin/realms/$R/clients/$CID/service-account-user" | jq -r .id)
# Checklist steps: regenerate the secret, grant read-only service-account roles, assign kc-admin-api as Default.
SEC=$(curl -s -X POST -H "$H" "$KC/admin/realms/$R/clients/$CID/client-secret" | jq -r .value)
curl -s -H "$H" "$KC/admin/realms/$R/clients/$RM/roles" \
  | jq -c '[.[] | select(.name == "view-users" or .name == "view-realm")]' \
  | curl -s -o /dev/null -w 'service-account roles -> %{http_code}\n' -H "$H" -H 'Content-Type: application/json' \
      -d @- "$KC/admin/realms/$R/users/$SAU/role-mappings/clients/$RM"
SID=$(curl -s -H "$H" "$KC/admin/realms/$R/client-scopes" | jq -r '.[] | select(.name == "kc-admin-api").id')
curl -s -o /dev/null -w 'kc-admin-api default -> %{http_code}\n' -X PUT -H "$H" \
  "$KC/admin/realms/$R/clients/$CID/default-client-scopes/$SID"
# SENSE-O's call path.
T=$(curl -s --data-urlencode grant_type=client_credentials --data-urlencode client_id=StackV \
  --data-urlencode client_secret="$SEC" "$KC/realms/$R/protocol/openid-connect/token" | jq -r .access_token)
P=$(echo "$T" | cut -d. -f2 | tr '_-' '/+'); while [ $(( ${#P} % 4 )) -ne 0 ]; do P="$P="; done
echo "$P" | base64 -d | jq -c '{aud, scope}'
for p in users groups; do
  curl -s -o /dev/null -w "GET /$p -> %{http_code}\n" -H "Authorization: Bearer $T" "$KC/admin/realms/$R/$p?max=1"
done
```

Expect `204` for both setup calls, an `aud` that contains `$KC/admin/realms/StackV`, a `scope` that contains
`kc-admin-api`, and `200` for both reads. Anything else means the checklist's `StackV` steps are no longer enough on
`NEW` (for example, the `kc-admin-api` scope is missing or the reads return `401`/`403`). Stop, report it with the
matching migration note, and update `docs/post-initialization-checklist.md` in the same change.

If no realm is mounted (clean clone), skip this check and say so in the report.

### Tear down

```sh
docker compose -p kc-update-verify down --volumes   # only this disposable project
```

Never run `down --volumes` against any other project.

## 6. Hand-off (end of stage 1)

- Do not run `scripts/publish-public.sh`, `scripts/publish-realm.sh`, or `scripts/release.sh` in stage 1.
- Report: files changed, check results, the `--version` output, runtime check status (including the Admin API check
  result or why it was skipped), notable release-note items (breaking changes from each "Migrating to X" section in
  range, CVEs, config-affecting changes), and that stage 2 publishes on the user's confirmation.
- Stop and wait. The user's confirmation of this summary is the authorization for stage 2.

# Stage 2: Collapse and Publish

Run only after the user confirms the stage 1 summary and asks to publish.

1. **Commit in the worktree** with the established style: `chore: Bump KC version to $NEW.`
2. **Collapse into the main tree.** Leave the worktree (keep it), then in the main checkout confirm
   `git status --short` is clean and `main` is checked out, and fast-forward: `git merge --ff-only <worktree-branch>`.
   If a fast-forward is impossible, stop and ask; do not create merge commits or rebase without approval.
3. **Pre-publish checks in the main tree** (it holds the ignored inputs the worktree lacks):
    - `.env` sets `PUBLIC_IMAGE` and `PRIVATE_IMAGE` (grep those keys only; never print other `.env` values).
    - `data/StackV-realm.json` exists (check with `ls`; never print contents).
    - Rerun the static checks from stage 1 step 3 against `main`.
4. **Publish:** `scripts/release.sh $NEW`. It builds and pushes the public image, then the private realm image, each
   with `$NEW` and `latest`. Publication is not atomic; if the realm step fails, report that the public tags already
   moved.
5. **Verify the registry:** for each repository, `docker buildx imagetools inspect <repo>:$NEW` and confirm
   `<repo>:latest` has the same digest. Optionally `docker run --rm <public>:$NEW --version`.
6. **Push git.** Push the worktree branch to `origin`. Pushing `main` is the user's call: ask, or open a PR from the
   branch, unless they have explicitly said to push `main`.
7. **Clean up:** remove the worktree and its local branch once `main` contains the commit (`git worktree remove`,
   `git branch -d`). Remove any local `sense-keycloak:verify` image if desired.
8. **Report:** commit SHA, published tags and digests per repository, git push status, and anything that failed.
