# docker build -t quay.io/virnao/sense-keycloak:$1 .
docker buildx build --platform=linux/amd64 -t quay.io/virnao/sense-keycloak:"$1" .
docker push quay.io/virnao/sense-keycloak:"$1"
