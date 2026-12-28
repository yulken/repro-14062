#!/bin/sh
# Live checks for traefik/traefik#14062 and PR 14526, against the k3d load balancer.
# Prints one line per case. The backend (whoami) echoes the request line and headers.
#
# Usage:
#   sh check.sh              Traefik cluster (issue14062), port 18080
#   PORT=18081 sh check.sh   ingress-nginx reference cluster (inginx-ref), port 18081
set -u

BASE_URL="http://localhost:${PORT:-18080}"

# fetch_body <path> [host header]
# Sets CODE (HTTP status) and BODY (what the backend returned).
fetch_body() {
  if [ -n "${2:-}" ]; then
    raw=$(curl -s -H "Host: $2" -w '\nHTTP:%{http_code}' "$BASE_URL$1")
  else
    raw=$(curl -s -w '\nHTTP:%{http_code}' "$BASE_URL$1")
  fi
  CODE=$(echo "$raw" | sed -n 's/^HTTP://p')
  BODY=$(echo "$raw" | sed '/^HTTP:/d')
}

# backend_request: the request line the backend received, or a placeholder.
backend_request() {
  line=$(echo "$BODY" | grep '^GET ' | head -1)
  echo "${line:-<no backend request>}"
}

# backend_header <name>: the value the backend received for a header, or a placeholder.
backend_header() {
  line=$(echo "$BODY" | grep -i "^$1" | head -1)
  echo "${line:-no $1}"
}


# Catch-all Ingress (api, file-request-example): no host, no rewrite-target.
CATCHALL_PATHS="/api/v1 /api/v1/users /api /private-space/foo/context.json"
for path in $CATCHALL_PATHS; do
  fetch_body "$path"
  echo "$path -> HTTP $CODE | backend: $(backend_request)"
done

# Ingress api-new: host new.test, rewrite-target /new.
echo "[host new.test, rewrite /new]"
NEW_HOST_PATHS="/api/v1 /api/v1/users /api"
for path in $NEW_HOST_PATHS; do
  fetch_body "$path" new.test
  echo "[host new.test, rewrite /new] $path -> HTTP $CODE | backend: $(backend_request)"
done

# Ingress abs-url: absolute-URL rewrite-target. Status and Location.
headers=$(curl -s -o /dev/null -D - -H 'Host: abs.test' "$BASE_URL/abs/x?y=1" | tr -d '\r')
status=$(echo "$headers" | sed -n 's|^HTTP/[0-9.]* \([0-9]*\).*|HTTP \1|p')
location=$(echo "$headers" | grep -i '^location:' || echo 'no Location')
echo "[abs.test, rewrite https://example.test/new] /abs/x?y=1 -> $status | $location"

# Ingress xfp-capture: regex capture, rewrite /$1, X-Forwarded-Prefix /prefix/$1.
fetch_body /xfp/abc xfp.test
echo "[xfp.test, rewrite /\$1, xfp /prefix/\$1] /xfp/abc -> $(backend_request) | $(backend_header X-Forwarded-Prefix)"

# Ingress impl-unanchored: ImplementationSpecific path /api, rewrite /new.
IMPL_PATHS="/v1/api/x /x/api/y /api/x"
for path in $IMPL_PATHS; do
  fetch_body "$path" impl.test
  echo "[impl.test, ImplementationSpecific /api, rewrite /new] $path -> HTTP $CODE | backend: $(backend_request)"
done
