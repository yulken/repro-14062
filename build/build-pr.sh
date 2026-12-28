#!/bin/sh
# Builds traefik/traefik PR 14526 at commit 20eeb24b and tags the image
# traefik-local:v3.8.1, which `run.sh pr` loads into the k3d cluster.
#
# Requires: git, go (go.mod asks for toolchain go1.27.5; Go downloads it), docker, k3d.
set -eu

PR_NUMBER=14526
COMMIT=20eeb24b

HERE=$(cd "$(dirname "$0")" && pwd)
LAB_DIR="$HERE/../lab/k3d"
WORK=${WORK:-/tmp/traefik-14062}
SRC_DIR="$WORK/traefik"

BINARY="$WORK/traefik-pr$PR_NUMBER"           # built here, kept for inspection
STAGED_BINARY="$LAB_DIR/traefik-pr$PR_NUMBER"  # copied into the Docker build context, removed on exit
BUILD_TAG="traefik-local:pr$PR_NUMBER"         # image from Dockerfile.pr
FINAL_TAG="traefik-local:v3.8.1"               # tag that run.sh pr uses

trap 'rm -f "$STAGED_BINARY"' EXIT

# 1. Source: clone once, fetch the PR head, check out the commit under test.
mkdir -p "$WORK"
if [ ! -d "$SRC_DIR/.git" ]; then
  git clone --filter=blob:none https://github.com/traefik/traefik.git "$SRC_DIR"
fi
git -C "$SRC_DIR" fetch origin "pull/$PR_NUMBER/head:pr-$PR_NUMBER"
git -C "$SRC_DIR" checkout -q "$COMMIT"

# 2. Binary: static Linux amd64 build of the Traefik command.
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -C "$SRC_DIR" -o "$BINARY" ./cmd/traefik

# 3. Image: Dockerfile.pr copies the binary in; then tag it for run.sh.
cp "$BINARY" "$STAGED_BINARY"
docker build -t "$BUILD_TAG" -f "$LAB_DIR/Dockerfile.pr" "$LAB_DIR"
docker tag "$BUILD_TAG" "$FINAL_TAG"

echo "image ready: $FINAL_TAG (PR $PR_NUMBER, commit $COMMIT)"
