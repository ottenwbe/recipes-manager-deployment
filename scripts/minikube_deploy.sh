#!/usr/bin/env bash
# Deploy the built images with Helm to minikube.
# Optionally takes a specific image tag as argument (defaults to the latest timestamped tag or 'latest').

set -e

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

echo "=== Finding Available Images ==="

# Function to find all timestamped tags
get_timestamped_tags() {
    minikube image ls | grep -E "ottenwbe.*:development-[0-9]{8}-[0-9]{6}" | while read -r line; do
        echo "$line" | cut -d: -f2
    done | sort -r
}

# Function to check if images exist with a given tag
check_images_exist() {
    local tag="$1"
    local missing=0
    for service in "recipes-manager-ui" "recipes-manager" "recipes-manager-recommender"; do
        if ! minikube image ls | grep -q "ottenwbe/$service:$tag"; then
            echo "  ✗ ottenwbe/$service:$tag (MISSING)"
            missing=$((missing + 1))
        else
            echo "  ✓ ottenwbe/$service:$tag"
        fi
    done
    return $missing
}

# If tag is provided, use it
if [ -n "${1:-}" ]; then
    TAG="$1"
    echo "Using provided tag: $TAG"
    if ! check_images_exist "$TAG"; then
        echo ""
        echo "Error: Required images with tag '$TAG' are missing."
        echo "Please run ./scripts/minikube_update.sh first to build and load images."
        exit 1
    fi
else
    # Try to find timestamped tags first
    TAG="$(get_timestamped_tags | head -1)"
    
    if [ -z "$TAG" ]; then
        # Fall back to 'latest' tag
        TAG="latest"
        echo "No timestamped images found, trying 'latest' tag..."
    else
        echo "Found timestamped tag: $TAG"
    fi
    
    if ! check_images_exist "$TAG"; then
        echo ""
        echo "Error: Required images with tag '$TAG' are missing."
        echo ""
        echo "Available ottenwbe images:"
        minikube image ls | grep obtenwbe || echo "  (none)"
        echo ""
        echo "Please run ./scripts/minikube_update.sh first to build and load images."
        exit 1
    fi
fi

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
