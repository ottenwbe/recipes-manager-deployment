# AGENTS.md

## Project overview

Deployment configuration for [recipes-manager](https://github.com/ottenwbe/recipes-manager) — Helm charts plus a single CLI for the local minikube workflow.

- `charts/recipe-manager/` – app chart (backend, UI, recommender, MongoDB, optional oauth2-proxy sidecar).
- `charts/keycloak-test/` – throwaway Keycloak for local auth testing (realm JSON, admin secret).
- `scripts/rmctl.sh` – the one CLI for the local workflow (`./scripts/rmctl.sh help`).
- `design/` – design documents.

## Dev vs production boundary

This repo's tooling targets **local development** (minikube). Production is a
separate concern tracked by the production-readiness work; the boundary today:

- **`scripts/rmctl.sh` is dev-only.** It assumes minikube, a local registry,
  localhost ports, and the `test-recipes-manager` namespace. Never run it
  against a non-local cluster. Production deploys go through a CI/CD pipeline
  (`helm upgrade --install` with production values), never from a laptop.
- **`charts/keycloak-test` is a disposable test fixture** — Keycloak
  `start-dev` mode, HTTP, ephemeral storage, seeded test user. Never deploy it
  outside isolated local testing; production uses a separately managed
  identity provider.
- **Dev values and tags are dev-only**: `values-keycloak-dev.yaml`,
  `values-test-local.yaml`, timestamped `development-*` image tags. Production
  uses its own values file with immutable image tags, real hosts, TLS, and
  production IdP settings.
- **In-cluster MongoDB is dev-only**: single instance, no auth, no backups —
  a convenience the chart deploys only when `db.enabled: true` (the chart
  default is `false`; the dev values files enable it). Production sets
  `db.enabled: false` and supplies the connection URI via
  `db.uriExistingSecret` (preferred) or `db.externalUri`.
- **Secrets**: dev credentials live in gitignored `values-local.yaml` files;
  production secrets come from an external secrets mechanism, never from this
  repo.
- **TLS verification disabled** for the local registry is a local-only
  convenience — never replicate it in a shared or production environment.

Production-readiness work (production values, secrets management, TLS,
reliability hardening, CI beyond lint, runbook) happens on dedicated branches;
boundary documentation is its first step.

## Commands

```sh
./scripts/rmctl.sh up                # start + build + load + deploy (--no-keycloak to skip Keycloak)
# CI gate — must pass on every push/PR (app chart lints with dev values: db is off by default)
helm lint -f charts/recipe-manager/values-keycloak-dev.yaml charts/recipe-manager
helm lint charts/keycloak-test
bash -n scripts/rmctl.sh             # quick syntax check
```

## License policy (repo is MIT)

- Anything we author, modify, or redistribute here must be MIT-compatible (MIT, Apache-2.0, BSD).
- No vendoring or copying copyleft code (GPL, AGPL, SSPL) into this repo or into images we build.
- Obvious exception — third-party services we run unmodified as part of the stack: MongoDB (SSPL) ships as the unmodified `docker.io/mongo:8` image. SSPL obligations only trigger when you offer MongoDB's functionality to third parties as a service (§13) or when you distribute the work — and MongoDB's own FAQ explicitly excludes building other applications on top of it and internal-only use. We run MongoDB as an internal component of the app (end users never interact with it) and neither modify nor redistribute it, so no SSPL obligation reaches this repo or our MIT code.
- Same logic covers the other bundled images: Keycloak (Apache-2.0), oauth2-proxy (MIT), ingress-nginx (Apache-2.0). If a service ever needs patching, prefer a sidecar/wrapper or upstream config over forking.
- Before adding a new service or image, check its license.

## Rules

- **One script entry point.** All local workflow goes into `scripts/rmctl.sh` as subcommands — no new standalone `minikube_*.sh` scripts.
- **Shell style:** `#!/usr/bin/env bash`, `set -euo pipefail`, shellcheck-clean. Config via env vars with sensible defaults (see the header of `rmctl.sh`).
- **Never commit secrets.** `values-local.yaml`, `myvals*.yml`, `local/`, and `values-development.yaml` are gitignored — commit only `.example` files. The Keycloak realm JSON is test-only and must not contain real credentials.
- **Charts must stay lint-clean** — `.github/workflows/ci.yml` runs `helm lint` on pushes to `master`/`feature/**`/`fix/**` and PRs to `master`.
- **Values layout:** `values.yaml` holds defaults; scenario files (`values-keycloak-dev.yaml`, `values-oauth2-proxy.yaml`, `values-test-local.yaml`) override them. New scenarios follow the same pattern.
- **Docs:** design documents live in `design/`; keep `README.md` in sync when commands change.
- **Commits:** conventional style (`feat:`, `fix:`, `chore:`, `ci:`, `docs:`).

## Environment quirks

- Docker CLI in this environment is a **Podman** shim; pushing to the local registry needs `podman push --tls-verify=false <image>`.
- Local registry for deployment-style testing: `registry:2` on `localhost:5000` (rmctl's `start` enables the minikube registry addon).
- `rmctl.sh` expects the sibling service repos (`recipes-manager-ui`, `recipes-manager`, `recipes-manager-recommender`) one directory up.