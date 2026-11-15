#!/usr/bin/env bash
# Deploy the latest built images with Helm to minikube.
# Optionally takes a specific image tag as argument (defaults to the latest timestamped tag).

set -e

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

echo "=== Finding Latest Timestamped Images ==="

# Function to find all timestamped tags
get_timestamped_tags() {
    minikube image ls | grep -E "ottenwbe.*:development-[0-9]{8}-[0-9]{6}" | while read -r line; do
        echo "$line" | cut -d: -f2
    done | sort -r
}

TAG="${1:-$(get_timestamped_tags | head -1)}"

if [ -z "$TAG" ]; then
    echo "Error: No timestamped images found in minikube."
    echo ""
    echo "Available ottenwbe images:"
    minikube image ls | grep ottenwbe || echo "  (none)"
    echo ""
    echo "Please run ./scripts/minikube_update.sh first to build and load images."
    exit 1
fi

echo "Found timestamped tag: $TAG"

echo "Verifying all service images exist..."
MISSING_IMAGES=0
for service in "recipes-manager-ui" "recipes-manager" "recipes-manager-recommender"; do
    if minikube image ls | grep -q "ottenwbe/$service:$TAG"; then
        echo "  ✓ ottenwbe/$service:$TAG"
    else
        echo "  ✗ ottenwbe/$service:$TAG (MISSING)"
        MISSING_IMAGES=$((MISSING_IMAGES + 1))
    fi
done

if [ $MISSING_IMAGES -gt 0 ]; then
    echo ""
    echo "Error: $MISSING_IMAGES required images are missing."
    echo "Please run ./scripts/minikube_update.sh first to build and load all images."
    exit 1
fi

echo "Deploying with Helm using tag: $TAG"

ensure_dev_values
helm_deploy_with_tag "$TAG"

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
