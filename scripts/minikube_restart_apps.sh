#!/usr/bin/env bash
# Restart the recipe-manager deployments after config or image changes.

set -e

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

kubectl rollout restart deployment.apps/recipe-manager \
    --namespace "$NAMESPACE"
kubectl rollout restart deployment.apps/recipes-manager-ui-app \
    --namespace "$NAMESPACE"
kubectl rollout restart deployment.apps/recipes-recommendation-app \
    --namespace "$NAMESPACE"
