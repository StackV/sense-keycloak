# Running the StackV Realm Outside the SENSE Image

This guide lets a collaborator initialize an upstream Keycloak container with the same runtime configuration used by
the SENSE image. Start with Docker Compose. The Kubernetes section is a configuration handoff for the team that owns
the target cluster; this repository intentionally does not maintain Kubernetes manifests.

## What to provide privately

Send the collaborator the following through an approved private channel:

- `StackV-realm.json`, named exactly as shown;
- `docker-compose.yml` from this repository; and
- this guide.

The realm export is a credential-bearing artifact: it may contain client secrets, identity-provider credentials, and
private signing keys. Do not send it through source control, tickets, or public chat, and do not include it in a
ConfigMap. The collaborator must rotate those values after initialization; see [Realm Lifecycle](realm-lifecycle.md).

The realm JSON alone cannot provide the branded SENSE login page. The realm-free SENSE platform image includes
`stackv-theme.jar` at `/opt/keycloak/providers/stackv-theme.jar`, so prefer that published image when it is available.
If the imported realm selects that theme and the platform image is unavailable, provide a compatible theme JAR and
build it into a Keycloak `26.7.4` image before startup. Do not treat a successful realm import as proof that the custom
theme is available.

## Docker Compose: recommended starting point

The checked-in `docker-compose.yml` is the portable configuration to share. It uses the same upstream Keycloak
version as the current Dockerfile, `26.7.4`, and applies this compatibility profile:

| Area           | Configuration                                                                                     |
|----------------|---------------------------------------------------------------------------------------------------|
| Database       | PostgreSQL; `KC_DB=postgres`; host `postgresql`, port `5432`, database/user `keycloak`            |
| HTTP and proxy | HTTP on `8080`, root relative path, `KC_HOSTNAME_STRICT=false`, and `KC_PROXY_HEADERS=xforwarded` |
| Management     | HTTP management interface on `9000`, with health and metrics enabled                              |
| Runtime        | Infinispan with `jdbc-ping`, `KC_SPI_COOKIE_SAME_SITE=None`, and `-Xms1024m -Xmx4096m`            |
| Features       | `preview`, `admin-fine-grained-authz:v1`, and `scripts:v1`                                        |
| Realm import   | Read-only mount at `/opt/keycloak/data/import`, started with `--import-realm`                     |

The `hostname-strict=false` and HTTP configuration match the existing trusted-network reference image. They are not an
Internet-facing security baseline. A collaborator exposing the service beyond that boundary must make and document
their own hostname, TLS, firewall, and proxy decisions rather than assuming this example supplies them.

When the realm-free SENSE platform image has been published, set `KEYCLOAK_IMAGE` to its immutable digest (or the
matching `26.7.4` tag) in the collaborator's private `.env` file. This retains the custom theme and optimized build
without disclosing the realm:

```dotenv
KEYCLOAK_IMAGE=quay.io/your-organization/sense-keycloak-platform:26.7.4
```

### Prepare files and credentials

Create a directory that contains the shared Compose file and a realm-import directory. Keep the realm file readable
only by the intended operator.

```text
stackv-keycloak/
├── docker-compose.yml
├── .env
└── realm-import/
    └── StackV-realm.json
```

`StackV-realm.json` follows Keycloak's required `<realm>-realm.json` import name. Use a private `.env` file with new
values; never use the example values embedded as Compose defaults for a persistent or shared deployment.

```dotenv
POSTGRESQL_PASSWORD=use-a-new-long-random-database-password
KC_BOOTSTRAP_ADMIN_USERNAME=local-admin
KC_BOOTSTRAP_ADMIN_PASSWORD=use-a-new-long-random-admin-password

# The imported file is next to the Compose file in this example.
KC_REALM_IMPORT_DIR=./realm-import

# Bind to loopback for a local install. Change deliberately only when a trusted proxy/firewall protects the service.
KEYCLOAK_HTTP_BIND=127.0.0.1
KEYCLOAK_HTTP_PORT=18080
KEYCLOAK_MANAGEMENT_BIND=127.0.0.1
KEYCLOAK_MANAGEMENT_PORT=19000
```

Before the first start, validate only the file structure and realm name; these commands do not print credential values:

```sh
jq empty realm-import/StackV-realm.json
jq -e '.realm == "StackV"' realm-import/StackV-realm.json >/dev/null
docker compose --env-file .env config --quiet
```

### Start and verify

```sh
docker compose --env-file .env up -d
docker compose --env-file .env ps

curl -fsS http://127.0.0.1:19000/health/ready
curl -fsS \
  http://127.0.0.1:18080/realms/StackV/.well-known/openid-configuration \
  | jq '{issuer, authorization_endpoint, token_endpoint, jwks_uri}'
```

If the discovered issuer or client redirect URIs name another host, update the realm's environment-specific values
through the agreed Keycloak administration process before clients use the service. Do not edit the JSON and expect an
already-initialized database to change.

### Import and lifecycle rules

`--import-realm` creates `StackV` only when that realm is absent from the PostgreSQL volume. Subsequent starts ignore
changes to the mounted JSON, including credentials, clients, and themes. For a disposable local trial, use a
separately named volume/project to test an updated export. Do not run `docker compose down --volumes` against a
persistent collaborator deployment without an approved backup and recovery plan.

After the first successful startup, establish permanent administrative access and replace every `_REGENERATE_THIS`
client or identity-provider secret with a newly generated value through the appropriate Keycloak or external-provider
workflow. Also rotate imported signing-key, SMTP, LDAP, and service-account credentials as applicable, then change or
remove the bootstrap administrator.

## Kubernetes: apply the same profile second

The cluster owner should express the Docker profile above in their deployment system. At minimum, its Keycloak
workload must have the following correspondence:

| Docker Compose behavior                 | Kubernetes equivalent                                                                                                                                                                                                 |
|-----------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `quay.io/keycloak/keycloak:26.7.4`      | Prefer the published realm-free SENSE platform image at the matching version or approved digest, so the custom theme is included. Do not silently substitute a later Keycloak version.                                |
| PostgreSQL service and named volume     | A persistent PostgreSQL service with credentials in a Secret and durable database storage. Set `KC_DB`, `KC_DB_URL_HOST`, `KC_DB_URL_PORT`, `KC_DB_URL_DATABASE`, `KC_DB_USERNAME`, and `KC_DB_PASSWORD` to match it. |
| Environment profile in the Compose file | Set the listed HTTP, management, health, metrics, proxy, cache, cookie, JVM, and bootstrap-admin variables in the Pod. Put passwords in Secrets, not manifests or ConfigMaps.                                         |
| `start --import-realm --features=...`   | Use the same Keycloak arguments. If a derivative image adds a provider such as the theme JAR, set build-time options before `kc.sh build` and run the prebuilt image consistently.                                    |
| Read-only host realm mount              | Mount `StackV-realm.json` from a Secret, read-only, at `/opt/keycloak/data/import/StackV-realm.json`. A Secret is required because exports can contain secrets and private keys.                                      |
| Management port `9000`                  | Probe `http://127.0.0.1:9000/health/ready` for readiness after enabling health. Restrict management-network access according to the cluster policy.                                                                   |
| `KC_PROXY_HEADERS=xforwarded`           | Configure the Ingress or proxy to supply trustworthy `X-Forwarded-*` headers. Preserve the reference's trusted-network assumption unless the cluster owner intentionally changes it.                                  |

For initial import, start one Keycloak replica against an empty database and wait for it to become ready before scaling
the workload. Multiple new pods should not race to initialize the same realm. As with Compose, importing is not a
reconciliation mechanism: after `StackV` exists, update it through an approved administration or migration process,
not by replacing the mounted Secret.

Before allowing client traffic, the cluster owner must review the export for hostnames, redirect URIs, web origins,
SSL requirements, and all credentials; set the public hostname and TLS behavior to suit the cluster's ingress; then
perform the credential rotation described above. Those environment-specific decisions intentionally belong to the
collaborator's Kubernetes deployment, not to this portable initialization bundle.
