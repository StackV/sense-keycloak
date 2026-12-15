# syntax=docker/dockerfile:1.7
ARG KC_VERSION=26.8.3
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

FROM quay.io/keycloak/keycloak:${KC_VERSION} AS runtime
COPY --from=builder /opt/keycloak/ /opt/keycloak/

# Default runtime parameters.
ENV KC_HTTP_MANAGEMENT_SCHEME=http
ENV KC_HOSTNAME_STRICT=false
ENV KC_HTTP_ENABLED=true
ENV KC_HTTP_PORT=8080
ENV KC_PROXY_HEADERS=xforwarded

# Java4Shell (CVE-2026-114938) mitigation: disable the HotSpot Base64 intrinsic until the bundled JDK is patched.
# JDK_JAVA_OPTIONS is read by the java launcher itself, so it survives deployments that override JAVA_OPTS_APPEND.
# See SECURITY.md before removing it.
ENV JDK_JAVA_OPTIONS=-XX:-UseBASE64Intrinsics

ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]

# Credential-bearing image. The realm is intentionally supplied as a BuildKit secret instead of in the
# build context. REALM_SHA256 makes a changed realm invalidate this otherwise secret-insensitive build step.
FROM runtime AS realm
USER root
ARG REALM_SHA256
RUN --mount=type=secret,id=realm,required=true \
    test -n "$REALM_SHA256" && \
    mkdir -p /opt/keycloak/data/import && \
    cp /run/secrets/realm /opt/keycloak/data/import/StackV-realm.json && \
    chmod 0644 /opt/keycloak/data/import/StackV-realm.json
USER 1000

# Realm-free, publishable platform image. This is the default Docker target.
FROM runtime AS public
