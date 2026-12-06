# Feature: External Identity Provider

## Status

Implemented. Verification results are recorded in the pull request or change summary.

## Problem

The `recipe-manager` Helm chart currently optionally deploys Keycloak alongside the application. This couples application upgrades and lifecycle to an identity provider that production and shared environments manage independently. It also mixes test realm data and bootstrap credentials into the application chart.

## Goals

- Keep authentication configurable while making the identity provider an external dependency.
- Let operators deploy the application chart without creating or changing Keycloak resources.
- Allow local integration tests to use a separately managed, disposable Keycloak installation.
- Keep client secrets out of ConfigMaps and ordinary Helm values; accept an existing Kubernetes Secret reference.
- Preserve the backend's existing Keycloak configuration contract.

## Scope

- Remove Keycloak StatefulSet, Service, realm ConfigMap, bootstrap Secret, and provider-specific ingress rules from `charts/recipe-manager`.
- Keep application auth settings in the app chart: enabled flag, issuer/realm address, client ID, callback host, and optional existing Secret name/key for the client secret.
- Inject an optional client secret into the backend from a referenced Kubernetes Secret using the existing `RECIPES_MANAGER_KEYCLOAK_CLIENTSECRET` environment variable.
- Move local test realm assets and Keycloak resources into an independent test-only chart/release.
- Update Minikube deployment helpers so the test identity provider is installed and ready before the application.

## Out of Scope

- Changing the backend's OIDC implementation or configuration names.
- Managing production Keycloak, its database, backups, upgrades, or realm lifecycle.
- Requiring the Keycloak Operator for ordinary local integration tests.
- Treating the test chart's credentials, HTTP ingress, or `start-dev` mode as production configuration.

## Acceptance Criteria

- Rendering the application chart creates no Keycloak workload, Service, Secret, realm ConfigMap, or Keycloak-specific ingress rule.
- Authentication remains disabled by default; enabling it configures only the application.
- When a client Secret reference is supplied, the backend receives that value from the referenced Secret and no rendered ConfigMap contains it.
- The independent test chart renders the Keycloak resources and test realm without owning application resources.
- The Minikube workflow upgrades the app first to remove legacy embedded Keycloak resources, then deploys the test identity provider and waits for readiness.
- Both charts pass Helm lint and render checks; scripts pass shell syntax checks.
