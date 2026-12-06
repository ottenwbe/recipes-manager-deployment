#!/usr/bin/env bash
# Build and load all Docker images into minikube using Makefiles,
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

# Get repository root
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Build and load UI image
echo "Building and loading UI image..."
cd "$REPO_ROOT/recipes-manager-ui"
# Use the docker.sh script which handles npm validation and docker build
./scripts/docker.sh build --type dev --tag "$DEV_TAG" --skip-validation
# Load image into minikube
docker save ottenwbe/recipes-manager-ui:$DEV_TAG | minikube image load -

# Build and load Recommender image
echo "Building and loading Recommender image..."
cd "$REPO_ROOT/recipes-manager-recommender"
# Use make docker-build to build with the tag
make docker-build TAG="$DEV_TAG"
# Load image into minikube
docker save docker.io/ottenwbe/recipes-manager-recommender:$DEV_TAG | minikube image load -

# Build and load Backend image
echo "Building and loading Backend image..."
cd "$REPO_ROOT/recipes-manager"
# Use make docker-dev to build with the tag
make docker-dev TAG="$DEV_TAG"
# Load image into minikube
docker save docker.io/ottenwbe/recipes-manager:$DEV_TAG | minikube image load -

# Return to deployment directory for Helm deployment
cd "$REPO_ROOT/recipes-manager-deployment"

echo "=== All images built and loaded with tag: $DEV_TAG ==="
echo "Deploying with Helm (oauth2-proxy is mandatory for recommender)..."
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
