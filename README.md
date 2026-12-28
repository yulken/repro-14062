# Live validation of the fix for traefik/traefik#14062

**The bug.** In Traefik's ingress-nginx compatibility provider, `rewrite-target` replaces only the part of the URL that the Ingress `path` matched, and keeps the rest. With `path: /api` and `rewrite-target: /`, the request `/api/v1` becomes `//v1` and Traefik answers 400. ingress-nginx sends `/` to the backend.

**The fix under test.** PR [#14526](https://github.com/traefik/traefik/pull/14526) (commit `20eeb24b`, base `v3.8`).

**What this repo does.** It applies the same Ingresses to three setups and compares what the backend receives:

| Setup | What it is |
|---|---|
| Official | Traefik v3.8.1 (official image), before the fix |
| PR build | Traefik built from `20eeb24b`, after the fix |
| ingress-nginx | ingress-nginx v1.15.1 (chart 4.15.1), the behavior Traefik tries to match |

## Summary

- 12 requests, 6 Ingresses with different settings (cases A1 to B2 below).
- **PR build and ingress-nginx gave identical results in all 12 requests.**
- Official Traefik differs from them in 6 requests, all in cases A1 to A4. In those, Traefik keeps the unmatched part of the path (`//v1`, `/new/v1`, `.json.json`) and the PR removes it.
- The other 6 requests behave the same on all three setups, so the PR changes nothing there.

## How the tests work

```
curl  -->  Traefik or ingress-nginx  -->  whoami (backend, echoes the request it received)
```

Each case is one Ingress (`lab/k3d/app.yaml`) plus one or more requests (`lab/k3d/check.sh`). The result is the request line that the backend received. A case passes when it matches ingress-nginx.

### The cases

Group A is about the bug itself. Group B checks other things the PR changes in the same file, for regressions.

| ID | Ingress name | `path` (pathType) | `rewrite-target` | Host | Why it is there |
|---|---|---|---|---|---|
| A1 | `api` | `/api` (Prefix) | `/` | any | The reported bug |
| A2 | `api-new` | `/api` (Prefix) | `/new` | `new.test` | Same bug with a target that is not `/` |
| A3 | `file-request-example` | `/private-space/foo/context` (Prefix) | `/context/foo.json` | any | The match ends inside a file name, so the leftover `.json` is appended again |
| A4 | `impl-unanchored` | `/api` (ImplementationSpecific) | `/new` | `impl.test` | Same fix on an `ImplementationSpecific` path; two requests check that `/api` in the middle of a path is still not routed |
| B1 | `abs-url` | `/abs` (Prefix) | `https://example.test/new` | `abs.test` | The PR changes absolute-URL rewrites |
| B2 | `xfp-capture` | `/xfp/(.*)` (ImplementationSpecific, `use-regex`), `x-forwarded-prefix: /prefix/$1` | `/$1` | `xfp.test` | The PR changes how `X-Forwarded-Prefix` is expanded |

"any" means no host rule on the Ingress.

## Results

"Expected" is what ingress-nginx returned for the same request. The PR build matched it in every row. `✗` marks an official-Traefik result that differs from it.

| Case | Request | Expected (= ingress-nginx = PR build) | Official Traefik v3.8.1 |
|---|---|---|---|
| A1 | `GET /api/v1` | 200, backend gets `GET /` | ✗ 400, backend not reached |
| A1 | `GET /api/v1/users` | 200, backend gets `GET /` | ✗ 400, backend not reached |
| A1 | `GET /api` | 200, backend gets `GET /` | same |
| A2 | `GET /api/v1` | 200, backend gets `GET /new` | ✗ backend gets `GET /new/v1` |
| A2 | `GET /api/v1/users` | 200, backend gets `GET /new` | ✗ backend gets `GET /new/v1/users` |
| A2 | `GET /api` | 200, backend gets `GET /new` | same |
| A3 | `GET /private-space/foo/context.json` | 200, backend gets `GET /context/foo.json` | ✗ backend gets `GET /context/foo.json.json` |
| A4 | `GET /api/x` | 200, backend gets `GET /new` | ✗ backend gets `GET /new/x` |
| A4 | `GET /v1/api/x` | 404 | same |
| A4 | `GET /x/api/y` | 404 | same |
| B1 | `GET /abs/x?y=1` | 302, `Location: https://example.test/new?y=1` | same |
| B2 | `GET /xfp/abc` | backend gets `GET /abc` and `X-Forwarded-Prefix: /prefix/abc` | same |

Requests for A2, A4, B1 and B2 are sent with the `Host` header of the case.

## Reproduce

Prerequisites: Docker, k3d, kubectl, helm, Go and git.

```sh
# 1. Official Traefik v3.8.1 (k3d cluster "issue14062", Traefik installed with Helm)
sh lab/k3d/run.sh baseline

# 2. Build the PR and run the same checks against it
sh build/build-pr.sh
sh lab/k3d/run.sh pr
```

`run.sh` ends by running `lab/k3d/check.sh`, which prints one line per request. Run it again at any time with `sh lab/k3d/check.sh`.

The ingress-nginx column comes from a second k3d cluster, with the same Ingresses:

```sh
sh lab/k3d/run-ingress-nginx.sh
```

Cleanup: `k3d cluster delete issue14062 inginx-ref`.

### Files

- `lab/k3d/`: `run.sh` (Traefik), `run-ingress-nginx.sh` (reference), `values-base.yaml`, `app.yaml` (Ingresses and whoami), `check.sh`, `Dockerfile.pr`.
- `build/build-pr.sh`: builds the PR binary and the image.
- The PR itself: https://github.com/traefik/traefik/pull/14526 (commit `20eeb24b`). `build/build-pr.sh` fetches that commit.
