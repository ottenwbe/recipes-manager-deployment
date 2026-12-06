#!/usr/bin/env bash
# Deploy the full test environment with Keycloak authentication enabled

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NAMESPACE="${NAMESPACE:-test-recipes-manager}"

# Override environment variables to enable Keycloak
export DEPLOY_TEST_KEYCLOAK=true

# Use the Keycloak-enabled values file
export DEV_VALUES="charts/recipe-manager/values-keycloak-dev.yaml"

cd "$REPO_ROOT/recipes-manager-deployment"

# Start minikube if not already running
"$SCRIPT_DIR/minikube_start.sh"

# Build and deploy everything (Keycloak will be deployed first)
"$SCRIPT_DIR/minikube_update.sh"

# Show the deployment status
kubectl get all -n "$NAMESPACE"

echo ""
echo "=== Keycloak Test Environment Deployed ==="
echo ""
echo "Keycloak is deployed and enabled in the backend."
echo ""
echo "Test credentials (set in charts/keycloak-test/values-local.yaml,"
echo "copied from values-local.yaml.example — gitignored, never committed):"
echo "  - Admin: admin / <admin.password>"
echo "  - User: testuser / <realm.testUserPassword>"
echo ""
echo "To access services:"
echo "  - UI: http://localhost:3000 (via port-forward)"
echo "  - Backend: http://localhost:8080 (via port-forward)"
echo "  - Keycloak (port-forward): http://localhost:32173/auth/realms/recipes"
echo "    (admin console: http://localhost:32173/auth/admin)"
echo "    kubectl port-forward -n $NAMESPACE svc/keycloak 32173:8080 &"
echo ""
echo "To port-forward all services:"
echo "  kubectl port-forward -n $NAMESPACE svc/ui-service 3000:80 &"
echo "  kubectl port-forward -n $NAMESPACE svc/recipes-manager-service 8080:8080 &"
echo ""
echo "Note: The backend will enforce authentication and ownership checks."
