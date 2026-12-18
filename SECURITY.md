# Security Guidance

## Deployment Boundary

The Compose file is a reference deployment expected to run behind a firewall or reverse proxy on a trusted network. It
binds Keycloak HTTP and management ports to loopback by default and uses insecure example credentials by default. It is
not an Internet-facing production baseline.

Before using it in a persistent or shared environment:

- Override the PostgreSQL and bootstrap-admin credentials.
- Keep the default loopback bindings, or restrict access to the selected HTTP and management ports.
- Terminate TLS at a trusted proxy and preserve the forwarded headers expected by Keycloak.
- Review realm SSL, redirect URI, web origin, direct-grant, service-account, and scope settings for the target
  environment.
- Pin and scan every distributed container image.

## Vulnerability Monitoring

Two non-publishing workflows watch for vulnerabilities in the pinned Keycloak version:

- `keycloak-release-watch` reads each new upstream release's "Security fixes" list. This is the first signal for
  Keycloak's own CVEs, because the bump pull request is labeled `security` on release day.
- `image-scan` scans the realm-free `public` image daily and tracks fixable high and critical findings in an
  `image-scan` issue. It covers the base OS packages, the bundled JDK, and Java libraries, plus Keycloak advisories
  published after a release. Scanners match on advisory package data, which can lag disclosure by days:
  CVE-2026-127227 was not detectable by package version when Keycloak 26.8.3 fixed it.

Both track this repository's pinned version, not what a server runs. Merging a bump or publishing an image does not
upgrade a deployment. To check a deployed version, run `scripts/kc-security-fixes.sh <deployed-version>` (it needs an
authenticated `gh`) for the upstream fixes it is missing, and dispatch `image-scan` with that version for dependency
findings. Deployment repositories should pin an explicit image version so this comparison is possible.

## JVM Vulnerability: Java4Shell (CVE-2026-114938)

Java4Shell is a heap overflow in the HotSpot Base64 intrinsic on x86-64 CPUs with AVX-512 VBMI. It affects OpenJDK
17.0.6 and newer, including the Red Hat OpenJDK bundled in upstream Keycloak images, and Keycloak is reported as
pre-auth exploitable in its default configuration. Red Hat rates it Critical.

**Fixed from Keycloak 26.8.3.** The upstream `26.8.3` image bundles `java-21-openjdk-21.0.13.1.2-1.2.el9`
(`21.0.13.1+2-LTS`), the RHEL 9 fix shipped in RHSA-2026:100567. The image and the Compose sample therefore no longer
set a JVM workaround. The `validate` workflow fails if the bundled JDK 21 is older than `21.0.13.1`.

**Older images remain vulnerable.** Keycloak `26.8.2` and earlier, including `26.8.2-2` and every earlier
`sense-keycloak-platform` or realm image tag, bundle a vulnerable JDK such as OpenJDK `21.0.13+9`. Upgrade them. Until
you can, set this on the container:

```text
JDK_JAVA_OPTIONS=-XX:-UseBASE64Intrinsics
```

- The `java` launcher reads `JDK_JAVA_OPTIONS` directly, so the flag survives deployments that replace
  `JAVA_OPTS_APPEND` for heap sizing. It is valid on every architecture.
- Do not substitute `-XX:UseAVX=2`; JVMs on ARM refuse to start with it.
- Verify that a running container picked it up: its log must contain
  `Picked up JDK_JAVA_OPTIONS: -XX:-UseBASE64Intrinsics`.
- Check the JDK bundled in any image with
  `docker run --rm --entrypoint java <image> -version`. Patched JDK 21 builds report `21.0.13.1` or newer.

## Credential-Bearing Artifacts

A Keycloak CLI realm export can include client secrets, identity-provider credentials, private signing keys, users, and
credential hashes. The local realm input is ignored by Git and excluded from the normal Docker build context; the
private Docker target receives it as a BuildKit secret and writes it into the resulting image. The Compose sample
instead mounts its optional realm input read-only from the host.

Consequently:

- Store realm exports and built images as secrets.
- Publish images only to registries with appropriate access controls.
- Do not attach unredacted exports to issues, logs, CI artifacts, or review comments.
- Treat credentials included in a distributed image as disclosed to everyone who can pull or inspect that image.
- Treat credentials in a mounted realm input as disclosed to everyone who can read its host directory or container
  mount.
- Sanitizing a JSON file prevents future disclosure but does not revoke values that were already exposed. Rotation is
  still required.

## Public Platform Image and Private Realm Image

The Dockerfile has a realm-free `public` target and a credential-bearing `realm` target. The public target contains the
optimized Keycloak configuration and SENSE theme, but the realm file is excluded from its build context. The realm
target receives the export as a BuildKit secret and copies it into the final private image.

Publish the `public` target only through `scripts/publish-public.sh` with an explicitly chosen public repository.
Publish the `realm` target only through `scripts/publish-realm.sh` to an access-controlled repository. Never retag or
expose a repository that previously held a realm-bearing image as public: old manifests, registry retention, or cached
pulls can preserve the export. Use a fresh public repository or tag namespace, and rotate credentials if any realm image
was exposed.

## Rotation After Initialization

Before allowing clients to use a newly initialized realm:

1. Change or remove the bootstrap administrator.
2. Rotate each confidential client secret in Keycloak and update the client application through a secure channel.
3. Rotate external identity-provider credentials at the provider, then update the Keycloak identity-provider
   configuration.
4. Replace imported realm signing keys. Keep old public keys available for at least the maximum relevant token lifetime
   before retiring them.
5. Rotate any SMTP, LDAP, service-account, or other credentials present in the imported configuration.
6. Verify authentication and token validation, then revoke or delete the old credentials and superseded image artifacts.

Detailed export and rotation steps are in
[docs/realm-lifecycle.md](docs/realm-lifecycle.md).

## Reporting

Do not report vulnerabilities, exposed credentials, or private key material in a public issue. Use GitHub private
vulnerability reporting instead: open the repository's **Security** tab and choose **Report a vulnerability**
(`https://github.com/StackV/sense-keycloak/security/advisories/new`). An established private channel to the maintainers
also works. Identify the affected artifact without reproducing its secret values, and begin rotation immediately.

Report vulnerabilities in Keycloak itself upstream, following the
[Keycloak security policy](https://github.com/keycloak/keycloak/security/policy).

The repository has GitHub secret scanning and push protection enabled. Push protection blocks pushes containing
recognized credential formats, but it does not recognize every realm-export secret, such as client secrets or
credential hashes. The `.gitignore` rules and the guidance above remain the primary safeguard.
