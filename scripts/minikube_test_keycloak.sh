#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEPLOY_TEST_KEYCLOAK=true
exec "$SCRIPT_DIR/minikube_test_env.sh"
