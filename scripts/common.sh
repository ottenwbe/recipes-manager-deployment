#!/usr/bin/env bash
# Shared helpers for the local minikube deployment scripts.

NAMESPACE="${NAMESPACE:-test-recipes-manager}"
RELEASE_NAME="${RELEASE_NAME:-test-recipes-manager}"
KEYCLOAK_RELEASE_NAME="${KEYCLOAK_RELEASE_NAME:-test-keycloak}"
DEPLOY_TEST_KEYCLOAK="${DEPLOY_TEST_KEYCLOAK:-true}"
CHART="charts/recipe-manager"
DEV_VALUES="${DEV_VALUES:-charts/recipe-manager/values-development.yaml.example}"
KEYCLOAK_CHART="charts/keycloak-test"
# Optional gitignored file with the test credentials (see values-local.yaml.example)
KEYCLOAK_LOCAL_VALUES="${KEYCLOAK_LOCAL_VALUES:-charts/keycloak-test/values-local.yaml}"

# Deploy (or upgrade) the Helm release with the given image tag.
helm_deploy_with_tag() {
    local TAG="$1"

    local keycloak_values_args=()
    if [ -f "$KEYCLOAK_LOCAL_VALUES" ]; then
        keycloak_values_args=(-f "$KEYCLOAK_LOCAL_VALUES")
    fi

    # Deploy Keycloak first if enabled, since backend depends on it
    if [ "$DEPLOY_TEST_KEYCLOAK" = "true" ]; then
        helm upgrade "$KEYCLOAK_RELEASE_NAME" "$KEYCLOAK_CHART" \
            --namespace "$NAMESPACE" \
            --create-namespace \
            --install \
            --wait \
            --timeout 10m \
            "${keycloak_values_args[@]}"

        kubectl -n "$NAMESPACE" rollout status statefulset/keycloak --timeout=300s
    fi

    # Then deploy the main application
    helm upgrade "$RELEASE_NAME" "$CHART" \
        --namespace "$NAMESPACE" \
        --create-namespace \
        --install \
        --wait \
        --timeout 5m \
        --set ui.image.tag="$TAG" \
        --set recipesManager.image.tag="$TAG" \
        --set recommender.image.tag="$TAG" \
        -f "$DEV_VALUES"
}
