# recipes-manager-deployment

Kubernetes deployment for recipes-manager and all its micro-services.

> **Note**: These scripts and configurations are primarily designed for **testing and development** purposes. TLS certificate verification is intentionally disabled for the local registry to simplify local development workflows.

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

Use the provided helper scripts for rapid local testing:

```bash
# Start minikube and enable required addons
./scripts/minikube_start.sh

# Clean, build and load all images into minikube, then deploy
./scripts/minikube_update.sh
```

## Helm Values

- `charts/recipe-manager/values.yaml` – stripped-down example values (committed to git).
- `charts/recipe-manager/values-development.yaml` – local development overrides (Keycloak enabled, development image tags). This file is **gitignored**; copy it from the committed example if it does not exist yet:

        cp charts/recipe-manager/values-development.yaml.example charts/recipe-manager/values-development.yaml

## Example Deployment on Minikube (Manual)

### Start and Deploy

1. Start Minikube

        minikube start --driver podman

1. Enable Ingress Addon

        minikube addons enable ingress

1. Enable registry addon (for local development/testing)

        minikube addons enable registry

1. Check if everything is running

        kubectl get nodes

1. Download deployment scripts by cloning this repository

        git clone https://github.com/ottenwbe/recipes-manager-deployment.git

1. Deploy

        ./scripts/minikube_deploy.sh

### Update Deployment

        ./scripts/minikube_deploy.sh <tag>

### Delete Deployment

To delete HELM deployment:

        helm delete test-recipes-manager --namespace test-recipes-manager

## Accessing and Testing the Deployed Applications

### Access services through Ingress

With the Podman driver, the Minikube node IP is not necessarily reachable
directly from the host. Start a local forward to the Ingress controller:

```bash
./ingress_test.sh
```

Keep the command running, then open `http://localhost:8080`. The same Ingress
routes the API at `/api`, the recommender at
`/api/v1/recommendation`, and Swagger at `/swagger`.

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

## Local Keycloak Testing

With `keycloak.enabled: true` (as in `values-development.yaml`), the chart deploys
Keycloak and preconfigures everything needed for local E2E auth testing:

- **Realm:** `recipes` (imported on first start from
  `charts/recipe-manager/files/recipes-realm.json` via `--import-realm`)
- **Client:** `recipes-manager` (public OIDC client, redirect URIs
  `http://localhost:8080/api/v1/oauth`, `http://localhost:3000/api/v1/oauth`)
- **Test user:** `testuser` / `testpassword` (email `testuser@recipes.local`,
  realm role `offline_access` so refresh/offline tokens are issued)
- **Admin console:** `admin` / `admin` (bootstrap admin, dev only!)

### Accessing Keycloak from the host

The browser must reach Keycloak under the **same hostname** the backend uses
in-cluster, so that OIDC issuer URLs match. The chart routes host
`keycloak` (from `keycloak.hostname`) through the ingress to the keycloak service.

1. Add to `/etc/hosts` on the host:

       127.0.0.1 keycloak

2. Start the ingress forward (same as above):

       ./scripts/ingress_test.sh   # forwards 127.0.0.1:8080 -> ingress controller

3. Keycloak is then reachable at `http://keycloak:8080/auth/realms/recipes`
   (e.g. `.well-known/openid-configuration`, admin console at
   `http://keycloak:8080/auth/admin`).

### Testing the login flow

- App + API: `http://localhost:8080/` (login via `/api/v1/auth/keycloak/login?signup=true`)
- Direct token grant (verify the test user):

      curl -X POST http://keycloak:8080/auth/realms/recipes/protocol/openid-connect/token \
        -d grant_type=password -d client_id=recipes-manager \
        -d username=testuser -d password=testpassword -d "scope=openid email offline_access"

Notes:

- `KC_HTTP_RELATIVE_PATH=/auth` keeps the legacy `/auth` prefix so the backend's
  in-cluster address `http://keycloak:8080/auth/realms/recipes` keeps working.
- `KC_HOSTNAME=keycloak` + `KC_HOSTNAME_STRICT=false` make the issuer
  `http://keycloak:8080/auth/realms/recipes` stable for both the browser (via
  `/etc/hosts` + ingress) and the backend (in-cluster service DNS).
- The realm is re-imported (`OVERWRITE_EXISTING`) on every Keycloak restart in
  dev mode; delete the StatefulSet to reset it completely.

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

## Security Notice

**⚠️ IMPORTANT**: This configuration uses default credentials for development convenience. **YOU MUST CHANGE THESE BEFORE USING IN PRODUCTION:**

- **Keycloak Admin Credentials** in `charts/recipe-manager/values.yaml` and `charts/recipe-manager/values-development.yaml`:
  ```yaml
  bootstrapAdminUsername: admin
  bootstrapAdminPassword: admin
  ```
  Change both `admin` to strong, unique passwords.

- **Keycloak Client Credentials** in `charts/recipe-manager/values-development.yaml`:
  ```yaml
  clientID: "recipes-manager"
  clientSecret: ""
  ```
  Set a strong `clientSecret` value.

- **MongoDB** uses the default configuration without authentication in development. For production, you should enable authentication and create proper users.

- **Keycloak** realm configuration: The deployment expects a realm named "recipes" to exist. You may need to create this realm and configure it appropriately for your use case.

## Third-Party Products

This deployment uses the following third-party products:

| Product | Purpose | License | Source Repository |
|---------|---------|---------|-------------------|
| [MongoDB](https://www.mongodb.com/) | Database storage | [SSPL](https://www.mongodb.com/legal/licensing) | [mongodb/mongo](https://github.com/mongodb/mongo) |
| [Keycloak](https://www.keycloak.org/) | Identity and Access Management | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [keycloak/keycloak](https://github.com/keycloak/keycloak) |
| [NGINX Ingress Controller](https://kubernetes.github.io/ingress-nginx/) | Kubernetes ingress controller | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [kubernetes/ingress-nginx](https://github.com/kubernetes/ingress-nginx) |
| [Minikube](https://minikube.sigs.k8s.io/) | Local Kubernetes cluster | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [kubernetes/minikube](https://github.com/kubernetes/minikube) |
| [Helm](https://helm.sh/) | Kubernetes package manager | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [helm/helm](https://github.com/helm/helm) |
| [Kubernetes](https://kubernetes.io/) | Container orchestration platform | [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) | [kubernetes/kubernetes](https://github.com/kubernetes/kubernetes) |

**License Note for Hobby Projects and Home Use:**

The licenses used by these third-party products are generally **suitable for hobby projects and home use**:

- **Apache 2.0 License**: Keycloak, NGINX Ingress, Minikube, Helm, and Kubernetes all use the permissive Apache 2.0 license, which allows free use, modification, and distribution with minimal restrictions. Perfect for personal and commercial use.

- **MongoDB SSPL**: The Server Side Public License (SSPL) is AGPL-based with additional requirements. For **development, testing, and local use**, MongoDB can be used freely. However, if you plan to offer MongoDB as a service to third parties, you may need a commercial license. For a hobby project running locally or for personal use, **MongoDB is fine to use**.

This repository is mainly for learning and testing. However, feel free to contribute if you are interested.

AI Agents helped to support with updating the latest changes.