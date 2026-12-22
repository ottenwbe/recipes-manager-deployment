# recipes-manager-deployment

Kubernetes deployment for recipes-manager and all its micro-services.

> **Note**: These scripts and configurations are primarily designed for **testing and development** purposes. TLS certificate verification is intentionally disabled for the local registry to simplify local development workflows.

> **Keycloak is test-only.** `charts/keycloak-test` is a small custom chart
> tailored to this application’s `recipes` realm, `recipes-manager` public
> client, local callback URLs, and seeded test user. It runs the upstream
> Keycloak container in `start-dev` mode over HTTP, with one replica and no
> durable database. It is intended only for isolated Minikube integration
> testing. **Do not use this chart, its realm, credentials, or configuration in
> production.** Production deployments must use a separately managed,
> production-configured identity provider.

## Local development vs production

This repository's tooling targets **local development** (minikube). Production
deployment is a separate concern; the production-readiness effort tracks the
remaining work. The boundary today:

| Dev-only — never production | Production path |
|---|---|
| `scripts/rmctl.sh` (minikube, local registry, localhost ports) | CI/CD pipeline deploying the app chart with production values (in progress) |
| `charts/keycloak-test` (Keycloak `start-dev`, seeded test user, HTTP, ephemeral) | Externally managed, production-configured identity provider |
| `values-keycloak-dev.yaml`, `values-test-local.yaml`, timestamped `development-*` image tags | Production values file: immutable image tags, real hosts, TLS, production IdP settings |
| In-cluster MongoDB without auth or backups (bundled only when `db.enabled: true`, which the dev values files set) | Set `db.enabled: false` and supply the connection URI via `db.uriExistingSecret`/`db.externalUri` — external/managed database, or a backed-up StatefulSet |
| Test credentials in gitignored `values-local.yaml` files | External secrets management |
| TLS verification disabled for the local registry | Valid certificates (e.g. cert-manager or provided certs) |

Rules of thumb:

- Never run `rmctl.sh` against a cluster that is not your isolated minikube.
- Never deploy `charts/keycloak-test` outside isolated local testing.
- Never reuse dev credentials, the test realm, or timestamped dev image tags in
  a shared or production environment.
- Detailed dev-only warnings live in the sections below (*Test-Only Keycloak*,
  *Local Development Notes*, *Security Notice*).

## Prerequisites

Before deploying, ensure you have the following tools installed:

- **minikube** — Kubernetes cluster for local development
- **kubectl** — Kubernetes command-line tool
- **helm** — Package manager for Kubernetes (v3+)
- **podman** or **docker** — Container engine

To verify installation:

```bash
minikube version
kubectl version --client
helm version
podman --version # or docker --version
```

## Quick Start for Local Testing

Use the central helper script for rapid local testing:

```bash
# Start Minikube, build/load app images, then deploy the app
./scripts/rmctl.sh up

# Same, including the disposable test Keycloak
./scripts/rmctl.sh up --keycloak
```

Individual steps are available as subcommands: `start`, `build`, `load`,
`deploy`, `restart`, `delete`, `status`, `logs`, `access`, `clean`, and
`cleanup-accounts`. Run `./scripts/rmctl.sh help` for the full list.

Before the first run, prepare local test-only passwords as described below.
## Helm Values

- `charts/recipe-manager/values.yaml` – default application values.
- `charts/recipe-manager/values-development.yaml.example` – committed local application settings used by the Minikube scripts.
- `charts/keycloak-test/values.yaml` – test-only chart defaults; Keycloak Ingress is disabled.
- `charts/keycloak-test/values-local.yaml.example` – template for the **gitignored** local credentials file.

Prepare the test credentials before running the Minikube scripts:

```bash
cp charts/keycloak-test/values-local.yaml.example charts/keycloak-test/values-local.yaml
```

Replace both placeholder passwords in `values-local.yaml` with unique local
test values. The scripts load this file automatically. Do not reuse these
credentials elsewhere or commit the file.

To supply custom values, set `DEV_VALUES` or `KEYCLOAK_LOCAL_VALUES` when invoking `./scripts/rmctl.sh`.

For a local deployment that uses an external identity provider, set
`RMCTL_DEPLOY_TEST_KEYCLOAK=false` and point `RMCTL_DEV_VALUES` at app values configured for
that provider. These helper scripts are still development tooling, not a
production deployment procedure. Production must deploy the application chart
with a separately managed, production-configured identity provider. The
`./scripts/rmctl.sh up --keycloak` command is only an alias for the Minikube
test workflow; it does not install a production-ready Keycloak service.
## Example Deployment on Minikube (Manual)

### Start and Deploy

1. Start Minikube

        minikube start --driver podman

1. Enable Traefik (default ingress addon in minikube 1.39+)

        minikube addons enable traefik

1. Enable registry addon (for local development/testing)

        minikube addons enable registry

1. Check if everything is running

        kubectl get nodes

1. Download deployment scripts by cloning this repository

        git clone https://github.com/ottenwbe/recipes-manager-deployment.git

1. Deploy the application stack and disposable test Keycloak
        ./scripts/rmctl.sh deploy --keycloak

### Update Deployment

        ./scripts/rmctl.sh deploy <tag>

### Delete Deployment

To delete the HELM deployment:

        ./scripts/rmctl.sh delete

## Accessing and Testing the Deployed Applications

### Access services through Ingress

With the Podman driver, the Minikube node IP is not necessarily reachable
directly from the host. Start a local forward to the Ingress controller:

```bash
./scripts/rmctl.sh access
```

Keep the command running, then open `http://localhost:8080`. The same Ingress
routes the API at `/api`, the recommender at
`/api/v1/recommendation`, and Swagger at `/swagger`.

To test the **Google Drive source** end-to-end (OAuth client, secrets, folder,
import), see [design/FEATURE_GOOGLE_DRIVE_TESTING.md](design/FEATURE_GOOGLE_DRIVE_TESTING.md).

The Minikube startup script limits the local Ingress controller to one Nginx
worker to avoid exhausting the Podman container's process limit.

### Testing the Frontend

1. Open your browser and navigate to the UI URL (e.g., `http://localhost:3000`)
2. Verify the following:
   - Page loads without errors
   - CSS/styling is applied correctly
   - Responsive design works on different screen sizes

Check frontend logs:

```bash
kubectl logs -n test-recipes-manager -l app=recipes-manager-ui -f
```

### Testing the Backend API

#### Health Check

```bash
curl http://localhost:8080/api/v1/recipes
```

#### List Recipes

```bash
curl http://localhost:8080/api/recipes
```

#### Create a Recipe

**Note:** All configuration must use the `RECIPES_MANAGER_` prefix.

```bash
curl -X POST http://localhost:8080/api/v1/recipes \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Test Recipe",
    "description": "A test recipe",
    "ingredients": ["ingredient1", "ingredient2"],
    "instructions": "Mix and cook"
  }'
```

#### Check Backend Logs

```bash
kubectl logs -n test-recipes-manager -l app=recipes-manager-api -f
```

### Verify Recommender Service

#### Health Check

Test the health check via port-forward:

```bash
kubectl port-forward -n test-recipes-manager svc/recipes-manager-recommender 5000:5000 &
# Access at http://localhost:5000/api/v1/recommendation/health

curl http://localhost:5000/api/v1/recommendation/health
```

#### Check Status
Check if the pods are running:

```bash
kubectl get pods -n test-recipes-manager -l app=recipes-manager-recommender

# View logs
kubectl logs -n test-recipes-manager -l app=recipes-manager-recommender -f
```

## Test-Only Keycloak (Minikube Only)

This is **not a production Keycloak deployment** and is not an official or
general-purpose Keycloak chart. It is a disposable fixture for testing this
application’s OIDC integration. Its imported `recipes` realm and `recipes-manager`
client are tailored to Recipes Manager; the client is public and the realm
contains a seeded test account. The chart uses Keycloak development mode, plain
HTTP, one replica, and ephemeral storage. Use a separately managed and properly
hardened identity provider for every shared or production environment.

Keycloak is deployed independently from the application as the `test-keycloak`
release using `charts/keycloak-test`. The application chart only receives
external identity-provider settings from the app values file selected by
`RMCTL_DEV_VALUES` (default: `charts/recipe-manager/values-development.yaml.example`).
For host-based login through the port-forward, that file must set
`keycloak.externalAddress` to `http://127.0.0.1:32173/auth/realms/recipes`;
`keycloak.address` remains the in-cluster URL.

- **Realm:** `recipes` (imported on first start from
  `charts/keycloak-test/files/recipes-realm.json` via `--import-realm`)
- **Client:** `recipes-manager` (public test OIDC client, with direct grants
  enabled only for local testing, and redirect URIs  `http://localhost:8080/api/v1/oauth`, `http://localhost:3000/api/v1/oauth`)
- **Test user:** `testuser` with the password from `charts/keycloak-test/values-local.yaml`
  (`realm.testUserPassword`, gitignored; see `values-local.yaml.example`), email
  `testuser@recipes.local`, realm role `offline_access` so refresh/offline tokens are issued
- **Admin console:** `admin` with the password from `values-local.yaml`
  (`admin.password`, gitignored; test-only bootstrap credentials)

### Accessing Keycloak from the host

The Keycloak Service is ClusterIP. The test chart disables Keycloak Ingress;
the only supported host access in this workflow is a local port-forward on
port 32173:
    kubectl port-forward -n test-recipes-manager svc/keycloak 32173:8080 &
    # or: minikube service keycloak -n test-recipes-manager

Keycloak is then reachable from the host (and from the UI running in the
browser) at:

    http://localhost:32173/auth/realms/recipes
    # admin console: http://localhost:32173/auth/admin

No `/etc/hosts` entry is needed. The app ingress and Keycloak Service use
separate local port-forwards:

- The browser only talks to `http://localhost:8080` (the app, via
  `./scripts/rmctl.sh access`, which forwards 127.0.0.1:8080 to the traefik
  ingress service) and `http://localhost:32173` (Keycloak, via the port-forward).
- `keycloak.externalAddress` in the app values file selected by `RMCTL_DEV_VALUES`  (= `http://127.0.0.1:32173/auth/realms/recipes`, rendered into the backend
  config) makes the backend's login redirect point the browser at the
  port-forward URL instead of the in-cluster one.
- The test chart leaves `KC_HOSTNAME` empty with `KC_HOSTNAME_STRICT=false`, so
  Keycloak derives the advertised URLs from each request's Host header:
  `http://localhost:32173/...` for the browser, `http://keycloak:8080/...`
  in-cluster. The backend discovers OIDC in-cluster via
  `keycloak.address` = `http://keycloak:8080/auth/realms/recipes` and accepts
  both that issuer and `keycloak.externalAddress` when verifying token `iss`.

### Testing the login flow

- App + API: `http://localhost:8080/` (login via `/api/v1/auth/keycloak/login?signup=true`)
- Direct token grant (verify the test user), from the host via the port-forward
  on localhost:32173:

      curl -X POST http://localhost:32173/auth/realms/recipes/protocol/openid-connect/token \
        -d grant_type=password -d client_id=recipes-manager \
        -d username=testuser -d password="$TESTUSER_PASSWORD" -d "scope=openid email offline_access"
      # TESTUSER_PASSWORD comes from charts/keycloak-test/values-local.yaml

  (in-cluster, e.g. from a debug pod, use `http://keycloak:8080/auth/...` instead)

Notes:

- `KC_HTTP_RELATIVE_PATH=/auth` keeps the legacy `/auth` prefix so the backend's
  in-cluster address `http://keycloak:8080/auth/realms/recipes` keeps working.
- `KC_HOSTNAME` is left **empty** with `KC_HOSTNAME_STRICT=false`
  (`charts/keycloak-test/values*.yaml`), so Keycloak derives advertised URLs
  (token-service, account-service, discovery doc) from each request's Host
  header: `http://localhost:32173/...` via the host port-forward,
  `http://keycloak:8080/...` in-cluster. Do not pin a bare `hostname: keycloak`:
  that keeps the host but makes the port dynamic (`keycloak:32173`), which
  browsers cannot resolve. The backend verifies token `iss` against
  `keycloak.address` (in-cluster) and `keycloak.externalAddress` (the forward
  URL) — see `internal/server/auth` (`NewIDTokenVerifier`/`CheckIssuer`).
- The test identity provider is disposable and uses Keycloak development mode.
  Do not reuse its credentials or HTTP port-forward outside Minikube.- Remove it independently with `helm uninstall test-keycloak -n test-recipes-manager`.

## Local Development Notes

### TLS Verification Disabled

For local development testing, TLS certificate verification is **intentionally disabled** when interacting with the local minikube registry. This includes:

- `podman push --tls-verify=false` in build scripts
- Registry configuration allowing HTTP connections

**⚠️ Important**: Do NOT disable TLS verification in production environments. These settings are only suitable for isolated local development.

### Kubernetes API Deprecation Warnings

When using minikube with Kubernetes v1.33+, you may see deprecation warnings like:
```
W1101 14:42:20.988287 warnings.go:70] v1 Endpoints is deprecated in v1.33+; use discovery.k8s.io/v1 EndpointSlice
```

These warnings are **harmless** and come from Kubernetes internally when it auto-creates Endpoints resources for Services. The `v1` Endpoints API is deprecated in favor of `discovery.k8s.io/v1` EndpointSlice, but both coexist in modern Kubernetes versions. The Helm chart has been updated to use current API versions (e.g., `autoscaling/v2` instead of `autoscaling/v2beta1`).

### Registry Setup

The local registry is accessed via `kubectl port-forward`, which creates a temporary tunnel to the minikube registry service. This connection is automatically cleaned up when scripts complete.

### Disclaimer

Feel free to contribute; the code is published under the MIT license.

**Project Status**: Alpha — by now this project exists only for learning purposes, not in productive use; it will not leave the alpha state.

## Security Notice

`charts/keycloak-test` uses local-only bootstrap credentials, a localhost-only HTTP port-forward,development mode, and a seeded test account. Keep it confined to an isolated
Minikube environment; do not reuse these credentials or settings elsewhere.

For a managed identity provider, set the app chart's `keycloak.address`,
`keycloak.clientID`, and `keycloak.host` values. If the provider requires a
client secret, create that Kubernetes Secret outside the chart and reference it
through `keycloak.clientSecret.existingSecret` and `keycloak.clientSecret.key`.
The app chart does not create identity-provider credentials.

MongoDB authentication is disabled in the local development setup. Configure
database authentication and credentials independently for any shared or
production environment.

The bundled database is itself optional. For production, set `db.enabled:
false` (the chart default) and point the app at an external database with
`db.uriExistingSecret` (preferred — keeps credentials out of values files) or
`db.externalUri`. Any MongoDB the driver supports works, including managed
`mongodb+srv://` endpoints.

## Third-Party Products

This deployment uses the following third-party products:

| Product | Purpose | License | Source Repository |
|---------|---------|---------|-------------------|
| [MongoDB](https://www.mongodb.com/) | Database storage | [SSPL](https://www.mongodb.com/legal/licensing) | [mongodb/mongo](https://github.com/mongodb/mongo) |
| [Keycloak](https://www.keycloak.org/) | Identity and Access Management | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [keycloak/keycloak](https://github.com/keycloak/keycloak) |
| [Traefik](https://traefik.io/) | Kubernetes ingress controller | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [traefik/traefik](https://github.com/traefik/traefik) |
| [Minikube](https://minikube.sigs.k8s.io/) | Local Kubernetes cluster | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [kubernetes/minikube](https://github.com/kubernetes/minikube) |
| [Helm](https://helm.sh/) | Kubernetes package manager | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [helm/helm](https://github.com/helm/helm) |
| [Kubernetes](https://kubernetes.io/) | Container orchestration platform | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [kubernetes/kubernetes](https://github.com/kubernetes/kubernetes) |

**License Note for Hobby Projects and Home Use:**

The licenses used by these third-party products are generally **suitable for hobby projects and home use**:

- **Apache 2.0 License**: Keycloak, NGINX Ingress, Minikube, Helm, and Kubernetes all use the permissive Apache 2.0 license, which allows free use, modification, and distribution with minimal restrictions. Perfect for personal and commercial use.

- **MongoDB SSPL**: The Server Side Public License (SSPL) is AGPL-based with additional requirements. For **development, testing, and local use**, MongoDB can be used freely. However, if you plan to offer MongoDB as a service to third parties, you may need a commercial license. For a hobby project running locally or for personal use, **MongoDB is fine to use**.

This repository is mainly for learning and testing. However, feel free to contribute if you are interested.

AI Agents, e.g. OpenCode and Mistral Vibe, helped to support with updating the latest changes.