KC_VERSION=${1:-${KC_VERSION}}

if [ -z "$KC_VERSION" ]; then
  echo "Warning: KC_VERSION not specified. Provide it via argument or environment variable."
  echo "Usage: $0 <version> or KC_VERSION=<version> $0"
  exit 1
fi

# docker build -t quay.io/virnao/sense-keycloak:$1 .
docker buildx build --platform=linux/amd64 --build-arg KC_VERSION="$KC_VERSION" \
  -t quay.io/virnao/sense-keycloak \
  -t quay.io/virnao/sense-keycloak:"$KC_VERSION" \
  .
docker push quay.io/virnao/sense-keycloak -a
