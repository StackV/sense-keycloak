# Realm Lifecycle

This runbook describes how to update the local realm input used to build a pre-initialized SENSE Keycloak image.

For direct upstream-container use, `docker-compose-native.yml`, which imports a provided realm file from
`data/realm-import/` instead. The native input follows the same export, review, and rotation procedures but requires
some more operator interaction and is missing some visual elements like our custom login screen.

Keycloak's CLI export is a server launch that exits after exporting. For a consistent export, stop every Keycloak node
that uses the database before running it. The online Admin Console provides only a partial, masked export and is not
suitable for image initialization, backup, or server migration.

## Export From A Deployed Realm

1. Schedule a maintenance window and prevent configuration or user changes.
2. Confirm the Keycloak image version and database connection settings.
3. Stop Nginx and every Keycloak node while leaving PostgreSQL available.

For the reference Compose stack:

```sh
docker compose stop nginx keycloak
scripts/export-realm.sh --output-dir /secure/path/stackv-realm-export
```

The helper requires a new absolute output path, starts PostgreSQL if needed, and runs the matching Compose image with
the supported directory export.

`--users skip` is the policy for image initialization and requires a directory export. If users are explicitly required,
choose and document a different user strategy. User exports can include credential hashes and require stricter handling.

The CLI export does not include user/admin events, persisted sessions, workflow state, or revoked tokens.

## Review The Export

Review the exported JSON for environment-specific values, including:

- client and identity-provider secrets;
- private realm signing keys and symmetric keys;
- users and credential hashes;
- SMTP, LDAP, and service-account credentials;
- redirect URIs, web origins, hostnames, and administrative URLs.

The destination remains ignored by Git. Never use `git add -f` for it.

## Rotate After Setup

An imported realm must not continue using credentials or private keys shipped in the reference image.

1. Sign in with the bootstrap administrator and establish the permanent administrator access path.
2. Regenerate each confidential client credential in Keycloak, update the corresponding client application, and test it
   before revoking the old value.
3. Generate new credentials at each external identity provider, update Keycloak, and verify login before revoking the
   imported value.
4. Add new realm signing-key providers at higher priority. Keep old public keys available during the maximum
   token-validation window, then disable and remove the imported private keys.
5. Rotate other imported credentials such as SMTP, LDAP, and service-account values.
6. Change or remove the bootstrap administrator and its temporary password.
7. Record the rotation without storing secret values in the audit record.
8. Remove or restrict superseded image tags and temporary export artifacts.

Exact rotation controls depend on the client and identity provider. Coordinate each change with the credential's owner
rather than changing both ends without a rollback path.

## Resume Service

Restart the deployment only after the export command exits and temporary artifacts are secured:

```sh
docker compose up -d
docker compose ps
curl -fsS http://localhost:9000/health/ready
curl -fsS \
  http://localhost:8080/realms/StackV/.well-known/openid-configuration \
  | jq '{issuer, authorization_endpoint, token_endpoint, jwks_uri}'
```
