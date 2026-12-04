#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NAMESPACE="${NAMESPACE:-test-recipes-manager}"

cd "$REPO_ROOT/recipes-manager-deployment"
"$SCRIPT_DIR/minikube_start.sh"
"$SCRIPT_DIR/minikube_update.sh"

kubectl get all -n "$NAMESPACE"
