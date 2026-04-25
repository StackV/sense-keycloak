id=$(docker ps | grep keycloak | awk '{print $1}')
docker exec -it $id /opt/jboss/keycloak/bin/standalone.sh \
    -Djboss.socket.binding.port-offset=222 -Dkeycloak.migration.action=export \
    -Dkeycloak.migration.provider=singleFile \
    -Dkeycloak.migration.realmName=StackV \
    -Dkeycloak.migration.usersExportStrategy=REALM_FILE \
    -Dkeycloak.migration.file=/opt/jboss/tmp/tmp-realm-export.json
