# Security Guidance

## Deployment Boundary

The Compose file is a reference deployment expected to run behind a firewall or reverse proxy on a trusted network. It
publishes Keycloak HTTP and management ports for diagnostics and uses insecure example credentials by default. It is not
an Internet-facing production baseline.

Before using it in a persistent or shared environment:

- Override the PostgreSQL and bootstrap-admin credentials.
- Restrict access to ports `8080` and `9000`.
- Terminate TLS at a trusted proxy and preserve the forwarded headers expected by Keycloak.
- Review realm SSL, redirect URI, web origin, direct-grant, service-account, and scope settings for the target
  environment.
- Pin and scan every distributed container image.

## Credential-Bearing Artifacts

A Keycloak CLI realm export can include client secrets, identity-provider credentials, private signing keys, users, and
credential hashes. The local realm input is ignored by Git, but the Dockerfile copies it into the resulting image. The
native Compose sample instead mounts its optional realm input read-only from the host.

Consequently:

- Store realm exports and built images as secrets.
- Publish images only to registries with appropriate access controls.
- Do not attach unredacted exports to issues, logs, CI artifacts, or review comments.
- Treat credentials included in a distributed image as disclosed to everyone who can pull or inspect that image.
- Treat credentials in a native realm input as disclosed to everyone who can read its host directory or container mount.
- Sanitizing a JSON file prevents future disclosure but does not revoke values that were already exposed. Rotation is
  still required.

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

Do not report exposed credentials or private key material in a public issue. Contact the repository maintainers through
an established private channel, identify the affected artifact without reproducing its secret values, and begin rotation
immediately.
