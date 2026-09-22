# Draft: Keycloak Realm Post-Initialization Checklist

This draft is for operators initializing the distributed `StackV` realm. Complete the checklist before allowing normal
client traffic.

## Initialize Access

1. Deploy against a new PostgreSQL volume so Keycloak imports the `StackV` realm.
2. Sign in with the bootstrap administrator.
3. Create and verify a permanent operator administrator before changing or removing bootstrap access.

## Configure Clients

### Portal

1. Open **Clients** and select `Portal`.
2. Keep the client public and enable Standard Flow.
3. Set Valid Redirect URIs to `https://<orchestrator-host>:<https-port>/*`.
4. Set Web Origins to the Portal's actual browser origin.
5. Verify tokens include `preferred_username`, `email`, `sub`, `realm_access.roles`, and `groups`.
6. Assign users `SYSTEM_AUTHORIZED_USER`.
7. Assign Portal administrators `SYSTEM_ADMIN` plus the applicable Keycloak role and user management roles.
8. Disable Direct Access Grants unless another known consumer requires them.

### StackV

1. Open **Clients** and select `StackV`.
2. Keep Client Authentication and Service Accounts enabled.
3. Open **Credentials**, regenerate the client secret, and store it in the orchestrator's external secret
   configuration.
4. Remove `_REGENERATE_THIS` from operational use.
5. In **Service account roles**, assign `realm-management` roles appropriate to the deployment:
   - Read-only administration: `view-users` and `view-realm`.
   - Full administration: `manage-users` and `manage-realm`.
6. Disable Standard Flow and Direct Access Grants unless another integration requires them. The documented backend use
   is the client-credentials grant.

## Identity Providers

1. Leave `globus_example` disabled. It is an inert sample with a placeholder secret.
2. Configure a real external identity provider only under a deliberate alias with newly issued credentials.
3. Verify provider discovery metadata and broker callbacks before enabling the provider.

## Rotate Realm Keys

1. Open **Realm settings**, then **Keys** and **Providers**.
2. Replace the imported RSA signing, RSA encryption, AES, and HMAC key providers.
3. Give replacement providers higher priority.
4. Retain old public signing keys through the maximum token lifetime, then retire the imported key providers.

## Review Realm Security

1. Make an explicit deployment decision for SSL enforcement, email verification, password reset, and brute-force
   protection. The imported realm disables each setting.
2. Create a non-admin test user if local login is required. The export does not contain users.

## Validate

1. Confirm the issuer and discovery endpoint use the external Keycloak base URL and the `StackV` realm.
2. Verify Portal login and expected user roles and claims.
3. Verify `StackV` can obtain and use client-credentials tokens.
4. Verify `GET /restapi/keycloak/capabilities` reports the intended service-account access.
