# Design: Local Authentication Test Environment

## Context

The application backend consumes Keycloak/OIDC settings from its config file and supports environment overrides with the `RECIPES_MANAGER_` prefix. Browser-based OIDC requires the browser and backend to use an issuer hostname whose discovery document and token endpoints remain reachable from both sides.

The application Helm release should not own the identity provider. Routine Minikube end-to-end testing still needs a known disposable realm, client, and test account.

## Decision

Use two independent Helm releases in the same Minikube namespace:

1. `test-keycloak` from `charts/keycloak-test` owns only a disposable Keycloak instance, its ClusterIP service, test realm import, and test-only credentials. It creates no Ingress by default.
2. `test-recipes-manager` from `charts/recipe-manager` owns only the application stack and receives the external issuer/client settings.

A local orchestration script starts Minikube and required addons, builds and loads the application images, then installs/upgrades Keycloak before the app. The backend performs OIDC discovery during startup, so the test provider must be ready first. The app ingress is forwarded on localhost:8080; Keycloak is separately forwarded from its ClusterIP service on localhost:32173. The backend uses the in-cluster issuer URL, while `keycloak.externalAddress` supplies the browser-facing port-forward URL.

The test chart wraps the upstream Keycloak container in development mode for a disposable Minikube integration environment. It imports the Recipes Manager `recipes` realm and its public `recipes-manager` test client, uses plain HTTP, has one replica, and has no durable database. It is not production-ready and must never be used for shared or production identity. The upstream Keycloak Operator and its separately published experimental Helm chart remain an option for a future operator-integration test.

## Application Chart Interface

- Keep the backend-facing `keycloak` configuration block because it is the current application contract.
- Keep `enabled`, `address`, `clientID`, and `host` as application configuration only.
- Replace inline/generated client-secret values with an optional existing Secret name and key. The app deployment exposes that value using `RECIPES_MANAGER_KEYCLOAK_CLIENTSECRET` via `secretKeyRef`.
- Remove Keycloak image, hostname, service, StatefulSet, bootstrap admin, and realm-import settings from the application chart.
- Keep app ingress configuration focused on app routes. The test chart does not expose Keycloak through Ingress; host access is a local port-forward.

## Test Chart Contents

`charts/keycloak-test` contains the Keycloak Service, StatefulSet, realm import ConfigMap, and local-only bootstrap Secret. It imports the existing `recipes` realm, including the public `recipes-manager` test client and `testuser` account. The test chart has a readiness probe against Keycloak's health endpoint. No test credentials or realm configuration are shared with the application chart.

The test chart is installed in the same namespace as the application so the stable service name `keycloak` works for backend discovery. This is a local-test convention, not a recommended shared-cluster tenancy model.

## Lifecycle and Failure Behavior

- The test identity-provider release is installed/upgraded first and readiness is awaited before deploying the application.
- App upgrades do not mutate Keycloak resources or import the realm again.
- The test Keycloak release can be removed independently; removing it does not uninstall the app.
- The app chart can instead point at a managed provider by overriding its `keycloak.address`, `keycloak.clientID`, and callback `keycloak.host` values.
- Local HTTP, development mode, ephemeral storage, and seeded credentials are restricted to an isolated Minikube test environment.

## Verification

- Helm lint and render both charts with their committed test values.
- Assert app-chart output contains no Keycloak resources or realm content.
- Assert test-chart output contains no application Deployments.
- Validate that a configured existing Secret becomes a `secretKeyRef` environment variable, not ConfigMap data.
- Run shell syntax checks and, when Minikube is available, execute the end-to-end script and check rollout status for all workloads.
