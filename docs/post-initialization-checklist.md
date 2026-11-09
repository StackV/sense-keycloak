# Draft: Keycloak Realm Post-Initialization Checklist

This draft is for operators initializing the distributed `StackV` realm on their own. Each section has a number of tasks
or notes to consider, and you should run through each section fully.

## Initialize Access

1. Deploy against a new PostgreSQL volume so Keycloak imports the `StackV` realm.
2. Sign into the admin management console with the bootstrap administrator. The address and credentials should have been
   printed out in the server logs and should look something like `https://keycloak.example.com/admin/master/console/`.
3. Open **Users** and create and verify a permanent operator administrator.
    1. Click on the new user to enter their details.
    2. Go to **Role Mappings**, and assign the `admin` realm role.
    3. Go to **Credentials**, and set a password.
4. Validate the login works and then remove the temporary admin user.

## Configure Clients

### Portal

1. Open **Clients** and select `Portal`.
2. Set Valid Redirect URIs to `https://<orchestrator-host>:<https-port>/*`.
3. You can leave Web Origins set to `+` or explicitly define it if needed.

### StackV

1. Open **Clients** and select `StackV`.
2. Open **Credentials**, regenerate the client secret, and store it for reference in the orchestrator's external secret
   configuration.
3. In **Service account roles**, assign two `realm-management` realm roles appropriate to the deployment:
    - Read-only administration: `view-users` and `view-realm`. Use this if the secret is going to be shared across
      insecure deployments or teams.
    - Full administration: `manage-users` and `manage-realm`. Use this if the secret is not going to be shared.
4. Open **Client scopes**, choose **Add client scope**, select the built-in `kc-admin-api` scope, and add it as
   **Default**. It must be Default rather than Optional because SENSE-O does not request scopes.

## Rotate Realm Keys

1. Open **Realm settings**, then **Keys** and **Providers**.
2. Replace the imported RSA signing, RSA encryption, AES, and HMAC key providers. To do this you will create a new
   provider with any name you like and priority `101` for the following types:

- `rsa-generated` for JWT signing.
- `rsa-enc-generated` for realm encryption; using RSA-OAEP.
- `aes-generated` for Keycloak symmetric encryption.
- `hmac-generated`; using HS512.

3. If the realm has not been used yet, you can remove the old providers. Otherwise, remove them after all existing
   tokens have expired.

## Identity Providers

1. Leave `globus_example` disabled. It can serve as an example of setting up external IdPs.
2. If needed, configure a separate external identity provider only under a deliberate alias with newly issued
   credentials. You'll also potentially need to configure an authorization flow for it as well.

## Final Touches

1. Make an explicit deployment decision for how you'll handle SSL, email verification, password reset, and brute-force
   protection. The imported realm has likely already disabled most if not all of these settings.
2. Create the first realm user. This user should likely be an administrator with the `_CLASS_SYSTEM_ADMIN` role.
   Configure credentials as desired. If the `StackV` client was set up with full administration rights, you can manage
   roles and users within the SENSE-O proxy panel. Otherwise, you will manage all users and groups in this management
   console.
3. Create any remaining users or configure specific settings as needed.

## Validate

1. Confirm the issuer and discovery endpoint use the external Keycloak base URL and the `StackV` realm.
2. Verify Portal login and expected user roles and claims.
3. Verify SENSE-O can obtain and use the `StackV` client-credential token. Its `scope` claim should include
   `kc-admin-api`.
4. Verify SENSE-O's `GET /restapi/keycloak/capabilities` reports the intended service-account access.
