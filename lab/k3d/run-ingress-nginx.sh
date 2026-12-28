#!/bin/sh
# Runs the same Ingresses against ingress-nginx, the reference for the expected results.
# Creates a separate k3d cluster, installs ingress-nginx with Helm, applies app.yaml, runs check.sh.
#
# Usage: sh run-ingress-nginx.sh
# Optional: CLUSTER (default inginx-ref), LB_PORT (default 18081)
#
# Requires: k3d, kubectl, helm, docker.
set -eu
CLUSTER=${CLUSTER:-inginx-ref}
LB_PORT=${LB_PORT:-18081}
KUBE_CONTEXT="k3d-$CLUSTER"
HERE=$(cd "$(dirname "$0")" && pwd)
# 1. Cluster. k3s ships its own Traefik; it is disabled so ingress-nginx is the only controller.
if ! k3d cluster list "$CLUSTER" >/dev/null 2>&1; then
  k3d cluster create "$CLUSTER" --servers 1 --agents 0 \
    -p "$LB_PORT:80@loadbalancer" \
    --k3s-arg "--disable=traefik@server:0" --wait --timeout 300s
fi
# 2. ingress-nginx. The chart creates the IngressClass "nginx" itself.
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx >/dev/null 2>&1 || true
helm repo update ingress-nginx >/dev/null
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx --version 4.15.1 \
  --kube-context "$KUBE_CONTEXT" -n ingress-nginx --create-namespace \
  --set controller.ingressClassResource.default=false \
  --set controller.service.type=LoadBalancer \
  --wait --timeout 5m
# 3. Same Ingresses and backend as the Traefik runs, without the first document (the IngressClass).
sed '1,/^---$/d' "$HERE/app.yaml" | kubectl --context "$KUBE_CONTEXT" apply -f -
kubectl --context "$KUBE_CONTEXT" rollout status deploy/whoami --timeout=120s
# 4. Run the live checks.
sleep 5
echo "### ingress-nginx chart 4.15.1 | port $LB_PORT"
PORT="$LB_PORT" sh "$HERE/check.sh"
