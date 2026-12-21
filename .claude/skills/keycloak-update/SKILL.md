---
name: keycloak-update
description: Bump this repository to a new upstream Keycloak release (e.g. "Keycloak 26.8.3 is released", "update KC", "bump Keycloak version", "review the kc-bump PR"). Reviews upstream breaking changes, updates every pinned version reference with scripts/bump-keycloak.sh, validates the upstream tag, runs static checks, builds and smoke-tests the public image, runs a disposable Compose runtime and Admin API check with the private realm, and publishes only in a separately authorized stage 2.
---

# Keycloak Version Update

Use this when a new upstream Keycloak release should become the repository's pinned version. Follow `AGENTS.md`
throughout; this skill only sequences it.

Inputs: `NEW` (target version, e.g. `26.8.3`). Derive `OLD` with `scripts/bump-keycloak.sh --current`.

The `keycloak-release-watch` GitHub workflow checks upstream every six hours. When it finds a newer release, it opens a
`kc-bump/$NEW` pull request with the mechanical bump and the upstream migration-note headings, then dispatches
`validate` (static checks, public image build, Compose runtime check against `master`). CI never sees the private
realm. If that branch exists, check it out into a worktree, start from it instead of re-bumping, and still run steps
1, 4, and 5 below. CI does not cover the StackV import or the Admin API check.

## 1. Pre-flight

1. Review what changed between `OLD` and `NEW`. Read both sources, for patch releases too:
    - The GitHub release page for `NEW` (`https://github.com/keycloak/keycloak/releases/tag/$NEW`) and for every
      release skipped between `OLD` and `NEW`. The docs release-notes index covers minors only.
    - The migration notes for every version after `OLD` up to and including `NEW`: the "Migrating to X" sections of
      `https://www.keycloak.org/docs/$NEW/upgrading/`. On release day that page often 404s or still shows the
      previous version. Read the source instead:
      `gh api "repos/keycloak/keycloak/contents/docs/documentation/upgrading/topics/changes/changes-${V//./_}.adoc?ref=$V" --jq .content | base64 -d`.
      Keycloak regularly ships breaking changes in patch releases. Many 26.x patch notes have a "Breaking changes"
      section, and the release page does not label them. For example, the 26.8.2 Admin REST API audience check
      appeared there only as the security fix "Admin API missing audience check".

   Flag anything touching:
    - build options (`kc.sh build`), login themes, `--import-realm`, health/metrics endpoints, PostgreSQL, or feature
      flags we enable in `docker-compose.yml` (`--features=...`);
    - how SENSE-O uses Keycloak: the Admin REST API, token claims (`aud`, `scope`), client scopes, service accounts,
      client credentials, and token introspection;
    - realm import validation. Upstream increasingly rejects configurations on import that it used to store, for
      example protocol mappers and client URI fields in 26.8.3;
    - notable CVE fixes. These justify the bump in the hand-off, but treat a fix named like "missing … check" or
      "… validation" as new enforcement that can reject requests that used to work, and read its migration note.

2. Gather evidence before editing. Both checks are read-only for the repository:
    - For each flagged change that depends on realm content, query `data/StackV-realm.json` (main checkout) with `jq`
      for names, types, and counts only, never secret values. Match mapper types exactly; for example, the OIDC user
      session note mapper is `oidc-usersessionmodel-note-mapper`, so a `session-note` filter misses it.
    - Run the step 5 runtime check against the upstream `NEW` image before bumping anything:
      `KEYCLOAK_IMAGE=quay.io/keycloak/keycloak:$NEW` overrides the Compose default.

   If the jump is minor or major, or any version in range has a "Breaking changes" section, summarize the risks and
   the evidence for the user. Stop before editing if the evidence shows a failure, or if a risk cannot be checked
   locally (for example, SENSE-O behavior that only SENSE-O exercises).
3. Confirm the upstream tag exists:
   `docker manifest inspect quay.io/keycloak/keycloak:$NEW >/dev/null && echo TAG_OK`
4. Isolate the work (worktree or branch); do not edit `main` directly. A worktree has no ignored inputs
   (`data/StackV-realm.json`, `.env`); use the main checkout's copies as described in step 5.

## 2. Bump every reference

```sh
scripts/bump-keycloak.sh "$NEW"
```

It rewrites the files that always track the pinned release (`Dockerfile`, `docker-compose.yml`, `README.md`,
`AGENTS.md`, `.env.example`), confirms that they agree, reports the bump size (`patch`/`minor`/`major`), and lists any
other mentions of `OLD` for manual review. Do not blindly rewrite those leftovers. `SECURITY.md`, for example, names
versions as historical facts. If a new file starts pinning the version, add it to `pinned_files` in the script.
Builder and runtime stages must keep sharing the single `KC_VERSION` arg.

If upstream changed something operator-visible, update `README.md`, `SECURITY.md`, or `docs/` in the same change.

## 3. Static checks

Run each as a separate command:

```sh
bash -n scripts/*.sh
scripts/bump-keycloak.sh --check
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

Report the bundled JDK version and check it for open Java advisories. Since 26.8.3 the upstream JDK is patched
for Java4Shell, so the image no longer sets `JDK_JAVA_OPTIONS`; `validate` fails if JDK 21 drops below `21.0.13.1`.
If a future Java advisory needs a JVM flag, add it with a `SECURITY.md` entry and a matching `validate` check.

Build the `realm` target only if the user asks and `data/StackV-realm.json` exists locally; that image is
credential-bearing and must not be pushed or shared.

## 5. Runtime check (recommended; ask before running if the user is not present)

Use a disposable project name so no persistent volume is touched. Mount a temporary copy of the StackV realm from
outside the repository. This works from a worktree, which lacks the ignored realm, and the copy cannot be committed.
Startup import of that realm is itself a check, since import validation tightens across releases.

```sh
docker ps --format '{{.Names}} {{.Ports}}'          # confirm 18080/19000 are free
REALM_DIR=$(mktemp -d /tmp/kc-verify-realm.XXXXXX)
cp /path/to/main-checkout/data/StackV-realm.json "$REALM_DIR/"   # never print it
chmod 755 "$REALM_DIR"; chmod 644 "$REALM_DIR/StackV-realm.json"   # container user must read it
KC_REALM_IMPORT_DIR="$REALM_DIR" docker compose -p kc-update-verify up -d --wait --wait-timeout 300
# Before the bump (step 1), also prefix KEYCLOAK_IMAGE=quay.io/keycloak/keycloak:$NEW.
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:19000/health/ready   # expect 200
docker compose -p kc-update-verify logs keycloak | grep -E "Realm 'StackV' imported|Import finished"
curl -s http://127.0.0.1:18080/realms/StackV/.well-known/openid-configuration | jq -r .issuer
docker compose -p kc-update-verify logs keycloak | grep -iE 'error|warn'   # compare against known deprecations
```

With no realm available (clean clone), skip the copy, check `/realms/master/...` instead, and say so in the report.

Known baseline warnings (26.8.x): deprecated `admin-fine-grained-authz:v1` (we enable it), default-enabled
`identity-brokering-api:v1`, `token-exchange:v1`, `twitter-broker:v1`, `shouldAttachRoute` deprecation, an
OpenTelemetry usage notice. Report anything new.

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
rm -rf -- "$REALM_DIR"                              # the exact directory created above; never a glob
```

Never run `down --volumes` against any other project. Delete only the temporary paths this run created, by their
recorded names; a pattern such as `/tmp/kc-*` or `$TMPDIR/tmp.*` can delete other programs' files.

## 6. Hand-off (end of stage 1)

- Do not run `scripts/publish-public.sh`, `scripts/publish-realm.sh`, or `scripts/release.sh` in stage 1.
- Report: files changed, check results, the `--version` output, runtime check status (including the Admin API check
  result or why it was skipped), notable release-note items (breaking changes from each "Migrating to X" section in
  range, CVEs, config-affecting changes), and that stage 2 publishes on the user's confirmation.
- If the work came from a `kc-bump/$NEW` pull request, report the `validate` run result for it as well.
- Stop and wait. The user's confirmation of this summary is the authorization for stage 2.

# Stage 2: Collapse and Publish

Run only after the user confirms the stage 1 summary and asks to publish.

If the bump came from a `kc-bump/$NEW` pull request, replace steps 1, 2, and 6. Push any extra commits to that
branch, and ask the user to merge the PR (or merge it with their explicit approval). Then pull `main` in the main
checkout and continue at step 3.

1. **Commit in the worktree** with the established style: `chore: Bump KC version to $NEW.`
2. **Collapse into the main tree.** Leave the worktree (keep it), then in the main checkout confirm
   `git status --short` is clean and `main` is checked out, and fast-forward: `git merge --ff-only <worktree-branch>`.
   If a fast-forward is impossible, stop and ask; do not create merge commits or rebase without approval.
3. **Pre-publish checks in the main tree** (it holds the ignored inputs the worktree lacks):
    - `.env` sets `PUBLIC_IMAGE` and `PRIVATE_IMAGE` (grep those keys only; never print other `.env` values).
    - `data/StackV-realm.json` exists (check with `ls`; never print contents).
    - Rerun the static checks from stage 1 step 3 against `main`.
4. **Publish:** `scripts/release.sh $NEW`. It builds and pushes the public image, then the private realm image, each
   with `$NEW`, `<major>.<minor>`, `<major>`, and `latest`. Publication is not atomic; if the realm step fails, report
   that the public tags already moved.
5. **Verify the registry:** for each repository, `docker buildx imagetools inspect <repo>:$NEW` and confirm
   `<repo>:<major>.<minor>`, `<repo>:<major>`, and `<repo>:latest` have the same digest. Optionally
   `docker run --rm <public>:$NEW --version`.
6. **Push git.** Push the worktree branch to `origin`. Pushing `main` is the user's call: ask, or open a PR from the
   branch, unless they have explicitly said to push `main`.
7. **Clean up:** remove the worktree and its local branch once `main` contains the commit (`git worktree remove`,
   `git branch -d`). Remove any local `sense-keycloak:verify` image if desired.
8. **Report:** commit SHA, published tags and digests per repository, git push status, and anything that failed.
