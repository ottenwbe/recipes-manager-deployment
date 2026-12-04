#!/usr/bin/env bash
# Build and load all Docker images into minikube with timestamped tags,
# then deploy them via Helm.

set -ex

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Generate timestamp for unique image tags
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
DEV_TAG="development-$TIMESTAMP"

echo "=== Building Images with Tag: $DEV_TAG ==="

# Clean environment first
echo "Cleaning environment..."
"$(dirname "${BASH_SOURCE[0]}")/minikube_clean.sh"

# Build and load UI image
echo "Building and loading UI image..."
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT/recipes-manager-ui"
./scripts/docker.sh build --type dev --tag "$DEV_TAG" --skip-validation
# Pipe the image into minikube image load (docker CLI is a podman shim here; docker save works by name)
# Strip docker.io/ prefix for minikube image load
docker save ottenwbe/recipes-manager-ui:$DEV_TAG | minikube image load -

# Build and load Recommender image
echo "Building and loading Recommender image..."
cd "$REPO_ROOT/recipes-manager-recommender"
TAG="$DEV_TAG" ./make_docker_for_minikube.sh
docker save ottenwbe/recipes-manager-recommender:$DEV_TAG | minikube image load -

# Build and load Backend image
echo "Building and loading Backend image..."
cd "$REPO_ROOT/recipes-manager"
TAG="$DEV_TAG" make docker-dev
docker save ottenwbe/recipes-manager:$DEV_TAG | minikube image load -

# Return to deployment directory for Helm deployment
cd "$REPO_ROOT/recipes-manager-deployment"

echo "=== All images built and loaded with tag: $DEV_TAG ==="
echo "Deploying with Helm..."
helm_deploy_with_tag "$DEV_TAG"

echo ""
echo "=== Deployment complete ==="
echo ""
echo "To access the services:"
echo "  UI:       minikube service -n $NAMESPACE ui-service"
echo "  Backend:  minikube service -n $NAMESPACE recipes-manager-service"
echo "  Recommender: minikube service -n $NAMESPACE recommendations-service"
echo ""
echo "Or use port-forwarding:"
echo "  kubectl port-forward -n $NAMESPACE svc/ui-service 3000:80"
echo "  kubectl port-forward -n $NAMESPACE svc/recipes-manager-service 8080:8080"
echo "  kubectl port-forward -n $NAMESPACE svc/recommendations-service 5001:5000"
