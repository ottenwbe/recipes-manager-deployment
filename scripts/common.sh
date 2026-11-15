#!/usr/bin/env bash
# Shared helpers for the local minikube deployment scripts.

NAMESPACE="${NAMESPACE:-test-recipes-manager}"
RELEASE_NAME="${RELEASE_NAME:-test-recipes-manager}"
CHART="charts/recipe-manager"
DEV_VALUES="${DEV_VALUES:-charts/recipe-manager/values-development.yaml}"
DEV_VALUES_EXAMPLE="${DEV_VALUES_EXAMPLE:-charts/recipe-manager/values-development.yaml.example}"

# Create the local development values file from the committed example if it does not exist.
ensure_dev_values() {
    if [ ! -f "$DEV_VALUES" ]; then
        echo "Creating local values file from example..."
        cp "$DEV_VALUES_EXAMPLE" "$DEV_VALUES"
    fi
}

# Deploy (or upgrade) the Helm release with the given image tag.
helm_deploy_with_tag() {
    local TAG="$1"
    # Use the chart path from current directory (./charts/recipe-manager)
    local CHART_PATH="./charts/recipe-manager"
    
    helm upgrade "$RELEASE_NAME" "$CHART_PATH" \
        --namespace "$NAMESPACE" \
        --create-namespace \
        --install \
        --set ui.image.tag="$TAG" \
        --set recipesManager.image.tag="$TAG" \
        --set recommender.image.tag="$TAG" \
        -f "$DEV_VALUES"
}
