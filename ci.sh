#!/usr/bin/env bash
set -euo pipefail

if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: uncommitted changes. Commit first, so the tag matches the code."
  git status --short
  exit 1
fi

cleanup() {
  docker rm -f ci-test >/dev/null 2>&1 || true
  rm -f /tmp/ci-image.tar /tmp/build-meta.json
}
trap cleanup EXIT
cleanup

IMAGE="${IMAGE:?set IMAGE, for example localhost:5000/p2-hello}"
DOCKERFILE="${DOCKERFILE:-Dockerfile.distroless}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
TAG=$(git rev-parse --short HEAD)

# Check if the image already exists in repository
if docker buildx imagetools inspect "$IMAGE:$TAG" >/dev/null 2>&1; then
  echo "$IMAGE:$TAG already exists, skipping build and push"
  exit 0
fi

# A builder that can build for several platforms.
# network=host so it can reach a registry on this machine's localhost.
docker buildx inspect ci-builder >/dev/null 2>&1 || \
  docker buildx create --name ci-builder --driver docker-container --driver-opt network=host
BUILDX="docker buildx --builder ci-builder"

for P in ${PLATFORMS//,/ }; do
  echo "== build $P"
  $BUILDX build --platform "$P" -f "$DOCKERFILE" -t "$IMAGE:$TAG" --load .

  echo "== test $P"
  docker run -d --name ci-test --platform "$P" -p 3099:3000 "$IMAGE:$TAG"
  for i in $(seq 1 30); do
    curl -fsS http://localhost:3099/health >/dev/null 2>&1 && break
    sleep 1
  done
  curl -fsS http://localhost:3099/health
  echo
  docker rm -f ci-test

  echo "== scan $P"
  docker save --platform "$P" "$IMAGE:$TAG" -o /tmp/ci-image.tar
  docker run --rm -v trivy-cache:/root/.cache/trivy \
    -v /tmp/ci-image.tar:/img.tar:ro -v "$PWD/.trivyignore":/.trivyignore:ro \
    aquasec/trivy image --input /img.tar --severity HIGH,CRITICAL \
    --ignorefile /.trivyignore --exit-code 1
  rm -f /tmp/ci-image.tar
done

echo "== push $PLATFORMS"
$BUILDX build --platform "$PLATFORMS" -f "$DOCKERFILE" -t "$IMAGE:$TAG" \
  --metadata-file /tmp/build-meta.json --push .

echo "== verify =="
LOCAL=$(python3 -c 'import json; print(json.load(open("/tmp/build-meta.json"))["containerimage.digest"])')
REMOTE=$(docker buildx imagetools inspect "$IMAGE:$TAG" | awk '/^Digest:/{print $2}')
echo "local:  $LOCAL"
echo "remote: $REMOTE"
[ -n "$LOCAL" ] && [ "$LOCAL" = "$REMOTE" ] || { echo "ERROR: registry digest does not match"; exit 1; }

WANT=$(echo "$PLATFORMS" | tr ',' '\n' | wc -l)
GOT=$(docker buildx imagetools inspect "$IMAGE:$TAG" | grep -c 'Platform: *linux/')
echo "platforms: want $WANT, got $GOT"
[ "$WANT" -eq "$GOT" ] || { echo "ERROR: wrong number of platforms in registry"; exit 1; }
echo "registry confirms $IMAGE:$TAG for $PLATFORMS"
