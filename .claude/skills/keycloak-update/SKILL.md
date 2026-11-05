---
name: keycloak-update
description: Bump this repository to a new upstream Keycloak release (e.g. "Keycloak 26.8.2 is released", "update KC", "bump Keycloak version"). Updates every pinned version reference, validates the upstream tag, runs static checks, builds and smoke-tests the public image, and optionally runs a disposable Compose runtime check. Never publishes images.
---

# Keycloak Version Update

Use this when a new upstream Keycloak release should become the repository's pinned version. Follow `AGENTS.md`
throughout; this skill only sequences it.

Inputs: `NEW` (target version, e.g. `26.8.2`). Derive `OLD` from `ARG KC_VERSION=` in `Dockerfile`.

## 1. Pre-flight

1. Review the changelog for `NEW`. Patch releases are listed only on the GitHub release page
   (`https://github.com/keycloak/keycloak/releases/tag/$NEW`); the docs release-notes index covers minors only. For
   minors also read `https://www.keycloak.org/docs/latest/upgrading/`. Flag anything touching build options
   (`kc.sh build`), login themes, `--import-realm`, health/metrics endpoints, PostgreSQL, feature flags we enable in
   `docker-compose.yml` (`--features=...`), and notable CVE fixes (these justify the bump in the hand-off).
   For a minor or major jump (not a patch), stop and summarize the risks to the user before editing.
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
```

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
docker compose -p kc-update-verify down --volumes   # only this disposable project
```

Known baseline warnings (26.8.x): deprecated `admin-fine-grained-authz:v1` (we enable it), default-enabled
`token-exchange:v1` etc., `shouldAttachRoute` deprecation, an OpenTelemetry usage notice. Report anything new.

Never run `down --volumes` against any other project.

## 6. Hand-off (end of stage 1)

- Do not run `scripts/publish-public.sh`, `scripts/publish-realm.sh`, or `scripts/release.sh` in stage 1.
- Report: files changed, check results, the `--version` output, runtime check status, notable release-note items
  (CVEs, config-affecting changes), and that stage 2 publishes on the user's confirmation.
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
7. **Clean up:** remove the worktree and its local branch once `main` contains the commit
   (`git worktree remove`, `git branch -d`). Remove any local `sense-keycloak:verify` image if desired.
8. **Report:** commit SHA, published tags and digests per repository, git push status, and anything that failed.
