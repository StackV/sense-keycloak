ARG KC_VERSION=26.7.2
FROM quay.io/keycloak/keycloak:${KC_VERSION} AS builder

WORKDIR /opt/keycloak
RUN keytool -genkeypair -storepass password -storetype PKCS12 -keyalg RSA -keysize 2048 -dname "CN=server" -alias server -ext "SAN:c=DNS:localhost,IP:127.0.0.1" -keystore conf/server.keystore

# Build parameters.
ENV KC_HEALTH_ENABLED=true
ENV KC_METRICS_ENABLED=true
ENV KC_DB=postgres
ENV KC_HTTP_RELATIVE_PATH=/

# Theme provider.
COPY data/theme.jar /opt/keycloak/providers/stackv-theme.jar

# Build optimized image.
RUN /opt/keycloak/bin/kc.sh build

FROM quay.io/keycloak/keycloak:${KC_VERSION}
COPY --from=builder /opt/keycloak/ /opt/keycloak/

# Default runtime parameters.
ENV KC_HTTP_MANAGEMENT_SCHEME=http
ENV KC_HOSTNAME_STRICT=false
ENV KC_HTTP_ENABLED=true
ENV KC_HTTP_PORT=8080
ENV KC_PROXY_HEADERS=xforwarded

# Realm import.
COPY data/StackV-realm.json /opt/keycloak/data/import/StackV-realm.json

ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
