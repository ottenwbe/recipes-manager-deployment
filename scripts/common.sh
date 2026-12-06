#!/usr/bin/env bash
# Shared helpers for the local minikube deployment scripts.

NAMESPACE="${NAMESPACE:-test-recipes-manager}"
RELEASE_NAME="${RELEASE_NAME:-test-recipes-manager}"
KEYCLOAK_RELEASE_NAME="${KEYCLOAK_RELEASE_NAME:-test-keycloak}"
DEPLOY_TEST_KEYCLOAK="${DEPLOY_TEST_KEYCLOAK:-true}"
CHART="charts/recipe-manager"
DEV_VALUES="${DEV_VALUES:-charts/recipe-manager/values-development.yaml.example}"
KEYCLOAK_CHART="charts/keycloak-test"
# Gitignored file with the test credentials (see values-local.yaml.example)
KEYCLOAK_LOCAL_VALUES="${KEYCLOAK_LOCAL_VALUES:-charts/keycloak-test/values-local.yaml}"
# oauth2-proxy values file (now mandatory for recommender service)
OAUTH2_PROXY_VALUES="${OAUTH2_PROXY_VALUES:-charts/recipe-manager/values-oauth2-proxy.yaml}"

# Deploy (or upgrade) the Helm release with the given image tag.
helm_deploy_with_tag() {
    local TAG="$1"

    # Deploy Keycloak first if enabled, since backend depends on it
    if [ "$DEPLOY_TEST_KEYCLOAK" = "true" ]; then
        if [ ! -f "$KEYCLOAK_LOCAL_VALUES" ]; then
            echo "Missing test Keycloak credentials: $KEYCLOAK_LOCAL_VALUES" >&2
            echo "Copy charts/keycloak-test/values-local.yaml.example to values-local.yaml and set both test passwords." >&2
            return 1
        fi

        helm upgrade "$KEYCLOAK_RELEASE_NAME" "$KEYCLOAK_CHART" \
            --namespace "$NAMESPACE" \
            --create-namespace \
            --install \
            --wait \
            --timeout 10m \
            -f "$KEYCLOAK_LOCAL_VALUES"

        kubectl -n "$NAMESPACE" rollout status statefulset/keycloak --timeout=300s
    fi

    # Then deploy the main application
    # oauth2-proxy is now mandatory for the recommender service
    local HELM_FILES=("-f" "$DEV_VALUES" "-f" "$OAUTH2_PROXY_VALUES")

    helm upgrade "$RELEASE_NAME" "$CHART" \
        --namespace "$NAMESPACE" \
        --create-namespace \
        --install \
        --wait \
        --timeout 5m \
        --set ui.image.tag="$TAG" \
        --set recipesManager.image.tag="$TAG" \
        --set recommender.image.tag="$TAG" \
        "${HELM_FILES[@]}"
}
