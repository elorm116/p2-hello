#!/usr/bin/env bash
set -euo pipefail

if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: uncommitted changes. Commit first, so the tag matches the code."
  git status --short
  exit 1
fi

cleanup() {
  docker rm -f ci-test >/dev/null 2>&1 || true
  rm -f /tmp/ci-image.tar
}
trap cleanup EXIT
cleanup

IMAGE="${IMAGE:?set IMAGE, for example localhost:5000/p2-hello}"
DOCKERFILE="${DOCKERFILE:-Dockerfile.distroless}"
TAG=$(git rev-parse --short HEAD)

echo "== build $IMAGE:$TAG from $DOCKERFILE"
docker build -f "$DOCKERFILE" -t "$IMAGE:$TAG" .

echo "== test =="
docker run -d --name ci-test -p 3099:3000 "$IMAGE:$TAG"
sleep 2
curl -fsS http://localhost:3099/health
echo

echo "== scan =="
docker save "$IMAGE:$TAG" -o /tmp/ci-image.tar
docker run --rm -v trivy-cache:/root/.cache/trivy \
  -v /tmp/ci-image.tar:/img.tar:ro -v "$PWD/.trivyignore":/.trivyignore:ro \
  aquasec/trivy image --input /img.tar --severity HIGH,CRITICAL \
  --ignorefile /.trivyignore --exit-code 1

echo "== push =="
docker push "$IMAGE:$TAG"

echo "== verify =="
LOCAL=$(docker inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$IMAGE:$TAG" | grep "^$IMAGE@" | cut -d@ -f2)
REMOTE=$(docker buildx imagetools inspect "$IMAGE:$TAG" | awk '/^Digest:/{print $2}')
echo "local:  $LOCAL"
echo "remote: $REMOTE"
[ -n "$LOCAL" ] && [ "$LOCAL" = "$REMOTE" ] || { echo "ERROR: registry digest does not match"; exit 1; }
echo "registry confirms $IMAGE:$TAG"
