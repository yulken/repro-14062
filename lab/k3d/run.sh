#!/bin/sh
# Reproduces traefik/traefik#14062 on a local k3d cluster, then runs check.sh.
#
# Usage:
#   sh run.sh baseline   official Traefik image (docker.io/traefik:v3.8.1)
#   sh run.sh pr         PR 14526 build (traefik-local:v3.8.1, made by build/build-pr.sh)
#
# Requires: k3d, kubectl, helm, docker.
set -eu

MODE=${1:-baseline}
case "$MODE" in
  baseline|pr) ;;
  *) echo "usage: $0 baseline|pr" >&2; exit 2 ;;
esac

CLUSTER=issue14062
KUBE_CONTEXT="k3d-$CLUSTER"
LB_PORT=18080
HERE=$(cd "$(dirname "$0")" && pwd)

TRAEFIK_TAG=v3.8.1
PR_REPO=traefik-local
PR_IMAGE="$PR_REPO:$TRAEFIK_TAG"

# 1. Cluster. k3s ships its own Traefik; it is disabled so the Helm one is the only one.
if ! k3d cluster list "$CLUSTER" >/dev/null 2>&1; then
  k3d cluster create "$CLUSTER" --servers 1 --agents 0 \
    -p "$LB_PORT:80@loadbalancer" \
    --k3s-arg "--disable=traefik@server:0" --wait --timeout 300s
fi

# 2. Test Ingresses and the whoami backend.
kubectl --context "$KUBE_CONTEXT" apply -f "$HERE/app.yaml"
kubectl --context "$KUBE_CONTEXT" rollout status deploy/whoami --timeout=120s

# 3. Traefik, from the Helm chart, with the values in values-base.yaml.
helm repo add traefik https://traefik.github.io/charts >/dev/null 2>&1 || true
helm repo update traefik >/dev/null

if [ "$MODE" = "pr" ]; then
  # The PR image is local: import it into the cluster and never pull it.
  k3d image import "$PR_IMAGE" -c "$CLUSTER"
  helm upgrade --install traefik traefik/traefik --kube-context "$KUBE_CONTEXT" \
    -n traefik --create-namespace -f "$HERE/values-base.yaml" \
    --set image.repository="$PR_REPO" --set image.tag="$TRAEFIK_TAG" \
    --set image.pullPolicy=Never --wait --timeout 5m
else
  helm upgrade --install traefik traefik/traefik --kube-context "$KUBE_CONTEXT" \
    -n traefik --create-namespace -f "$HERE/values-base.yaml" \
    --wait --timeout 5m
fi

# 4. Report which image is running, then run the live checks.
sleep 5
RUNNING_IMAGE=$(kubectl --context "$KUBE_CONTEXT" -n traefik get pods \
  -o jsonpath='{.items[0].spec.containers[0].image}')
echo "### mode: $MODE | image: $RUNNING_IMAGE"
sh "$HERE/check.sh"
