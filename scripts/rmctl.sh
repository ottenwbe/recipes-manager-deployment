#!/usr/bin/env bash
# rmctl.sh — central CLI for the local recipes-manager dev/deploy workflow.
#
# Replaces the previous minikube_*.sh, ingress_test.sh, and
# cleanup_duplicate_accounts.sh scripts. Run with `help` for all commands.
#
# Configuration via environment variables (all optional):
#   NAMESPACE              Kubernetes namespace            (default: test-recipes-manager)
#   RELEASE_NAME           Helm release for the app        (default: test-recipes-manager)
#   KEYCLOAK_RELEASE_NAME  Helm release for test Keycloak  (default: test-keycloak)
#   DEPLOY_TEST_KEYCLOAK   Deploy test Keycloak on deploy  (default: true; use --no-keycloak to skip)
#   DEV_VALUES             App values file                 (default: values-keycloak-dev.yaml)
#   KEYCLOAK_LOCAL_VALUES  Keycloak credentials file       (default: charts/keycloak-test/values-local.yaml)
#   DOCKER                 Container CLI                   (default: docker; the podman shim works)
#   INGRESS_PORT           Host port for `access`          (default: 8080)
#   KEYCLOAK_PORT          Host port for Keycloak          (default: 32173)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$DEPLOY_DIR/.." && pwd)"

NAMESPACE="${NAMESPACE:-test-recipes-manager}"
RELEASE_NAME="${RELEASE_NAME:-test-recipes-manager}"
KEYCLOAK_RELEASE_NAME="${KEYCLOAK_RELEASE_NAME:-test-keycloak}"
DEPLOY_TEST_KEYCLOAK="${DEPLOY_TEST_KEYCLOAK:-true}"
DEV_VALUES="${DEV_VALUES:-}"
APP_CHART="$DEPLOY_DIR/charts/recipe-manager"
KEYCLOAK_CHART="$DEPLOY_DIR/charts/keycloak-test"
KEYCLOAK_LOCAL_VALUES="${KEYCLOAK_LOCAL_VALUES:-$DEPLOY_DIR/charts/keycloak-test/values-local.yaml}"
DOCKER="${DOCKER:-docker}"
INGRESS_PORT="${INGRESS_PORT:-8080}"
KEYCLOAK_PORT="${KEYCLOAK_PORT:-32173}"
INGRESS_NAME="recipes-manager-ingress"
CONTROLLER_NAMESPACE="ingress-nginx"
CONTROLLER_SERVICE="ingress-nginx-controller"
TAG_PREFIX="development-"
SERVICES=(recipes-manager-ui recipes-manager recipes-manager-recommender)
# Matches "ottenwbe/<service>:development" and timestamped ":development-YYYYmmdd-HHMMSS" tags
SERVICES_RE="recipes-manager-ui|recipes-manager|recipes-manager-recommender"
DEV_IMAGE_RE="ottenwbe/(${SERVICES_RE}):development(-[0-9]{8}-[0-9]{6})?$"
TIMESTAMPED_TAG_RE="development-[0-9]{8}-[0-9]{6}"

log() { printf '==> %s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
rmctl.sh — central CLI for the local recipes-manager workflow on minikube.

Usage: ./scripts/rmctl.sh <command> [options]

Cluster:
  start [--clean]              Start minikube (podman driver, containerd runtime)
                               with ingress and registry addons.
                               --clean deletes any existing cluster first.
  status                       Show minikube status, Helm releases, pods,
                               services, and ingress.

Build & load:
  build [--tag TAG]            Build all service images (UI, backend, recommender).
                               Default tag: development-<YYYYmmdd-HHMMSS>.
  load  [--tag TAG]            Load built images into minikube.
                               Default: latest timestamped tag found locally.

Deploy:
  deploy [TAG] [--no-keycloak] Helm upgrade --install of the app chart.
                               Default TAG: latest timestamped tag in minikube.
                               Keycloak is deployed by default. Use --no-keycloak
                               to skip Keycloak deployment.
  update [--tag TAG] [--no-keycloak]  Build, load, write values, and deploy updated images.
                               Same as build + load + write-values + deploy. Does NOT restart
                               the cluster. Useful for iterative development.
  restart                      Rollout-restart all app deployments.
  delete [--keep-keycloak]     Helm uninstall the app release
                               (and the Keycloak release unless --keep-keycloak).

Image values:
  write-values [--tag TAG] [--output FILE]  Write Helm values file with pinned
                               image digests. Default: use latest built images,
                               output to values-generated.yaml.
  print-values [--tag TAG]    Print Helm values YAML with pinned image digests
                               to stdout.

Inspect & test:
  logs <svc> [-f]              Tail logs of a service.
                               svc: ui | backend | recommender | keycloak | db
  access [--port N]            Port-forward the ingress controller (and Keycloak
                               if deployed) for manual browser/API testing.
                               Default port: 8080. Keycloak: 32173.

Flows & maintenance:
  up [--no-keycloak]           start + build + load + write-values + deploy in one go.
                               Keycloak is deployed by default. Use --no-keycloak
                               to skip it.
  clean [--deep]               Remove development images locally and in minikube.
                               --deep also wipes node_modules, __pycache__,
                               and backend build artifacts.
  cleanup-accounts [--dry-run] [--namespace NS]
                               Dedupe MongoDB accounts (same email, different
                               OIDC subject); keeps the oldest account per email.
  help                         Show this help.

Environment overrides: NAMESPACE, RELEASE_NAME, KEYCLOAK_RELEASE_NAME,
DEV_VALUES, KEYCLOAK_LOCAL_VALUES, DEPLOY_TEST_KEYCLOAK, DOCKER,
INGRESS_PORT, KEYCLOAK_PORT.
EOF
}

# --- shared helpers ---------------------------------------------------------

# Get the digest of a local Docker image
get_image_digest() {
    local image="$1"
    $DOCKER inspect --format='{{index .RepoDigests 0}}' "$image" 2>/dev/null || \
        $DOCKER inspect --format='{{.Id}}' "$image" 2>/dev/null || \
        echo ""
}

# Generate Helm values YAML with pinned image digests
generate_values_yaml() {
    local tag="$1"
    local svc ref digest
    
    cat <<'EOF'
# Auto-generated values with pinned image digests
# Created by: rmctl.sh write-values
# To use: helm upgrade --install -f this file

image:
  pullPolicy: IfNotPresent
  registry: localhost

ui:
  image:
    name: "ottenwbe/recipes-manager-ui"
    registry: "localhost"
EOF
    
    # Get UI image info
    ref="ottenwbe/recipes-manager-ui:$tag"
    digest=$(get_image_digest "$ref")
    if [ -n "$digest" ]; then
        echo "    digest: \"$digest\""
    fi
    echo "    tag: \"$tag\""
    echo ""
    
    cat <<'EOF'
recipesManager:
  image:
    name: "ottenwbe/recipes-manager"
    registry: "localhost"
EOF
    
    # Get backend image info
    ref="ottenwbe/recipes-manager:$tag"
    digest=$(get_image_digest "$ref")
    if [ -n "$digest" ]; then
        echo "    digest: \"$digest\""
    fi
    echo "    tag: \"$tag\""
    echo ""
    
    cat <<'EOF'
recommender:
  image:
    name: "ottenwbe/recipes-manager-recommender"
    registry: "localhost"
EOF
    
    # Get recommender image info
    ref="ottenwbe/recipes-manager-recommender:$tag"
    digest=$(get_image_digest "$ref")
    if [ -n "$digest" ]; then
        echo "    digest: \"$digest\""
    fi
    echo "    tag: \"$tag\""
    echo ""
    
    # Include other default values
    cat <<'EOF'
# oauth2-proxy and other settings from default values
db:
  enabled: false
  externalUri: ""
  image:
    registry: docker.io
    name: mongo
    tag: 8

keycloak:
  enabled: false
EOF
}

# Ensure required Kubernetes secrets exist for oauth2-proxy and recommender
cmd_ensure_secrets() {
    log "Ensuring required Kubernetes secrets exist"
    
    local secrets_to_create=(
        "oauth2-proxy-client:client-secret:test-client-secret"
        "oauth2-proxy-cookie:cookie-secret"
        "recommender-secrets:backend-token"
    )
    
    for secret_spec in "${secrets_to_create[@]}"; do
        IFS=':' read -r secret_name key value <<< "$secret_spec"
        
        # Generate random value for secrets that need it
        if [ -z "$value" ]; then
            # 16 hex characters = 32 bytes (AES-256)
            value=$(openssl rand -hex 16)
        fi
        
        # Check if secret exists
        if ! kubectl -n "$NAMESPACE" get secret "$secret_name" >/dev/null 2>&1; then
            log "  creating secret: $secret_name"
            kubectl -n "$NAMESPACE" create secret generic "$secret_name" \
                --from-literal="$key"="$value"
        else
            log "  secret exists: $secret_name"
        fi
    done
}

latest_local_tag() {
    $DOCKER images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null \
        | grep -E "ottenwbe/(${SERVICES_RE}):${TIMESTAMPED_TAG_RE}$" 2>/dev/null \
        | sed -E 's/.*:([^:]+)$/\1/' | sort -r | head -1 || true
}

latest_minikube_tag() {
    minikube image ls 2>/dev/null \
        | grep -oE "${TIMESTAMPED_TAG_RE}" | sort -r | head -1 || \
    # Fallback: try 'latest' tag if no timestamped tags found
    minikube image ls 2>/dev/null | grep -oE "latest$" | head -1 || true
}

image_ref() {
    # Prefer the short name; fall back to the docker.io/ prefixed name
    # produced by some build targets.
    local svc="$1" tag="$2"
    if $DOCKER image inspect "ottenwbe/$svc:$tag" >/dev/null 2>&1; then
        printf 'ottenwbe/%s:%s' "$svc" "$tag"
    else
        printf 'docker.io/ottenwbe/%s:%s' "$svc" "$tag"
    fi
}

print_access_info() {
    cat <<EOF

=== Deployment complete ===

To access the services:
  UI:          minikube service -n $NAMESPACE ui-service
  Backend:     minikube service -n $NAMESPACE recipes-manager-service
  Recommender: minikube service -n $NAMESPACE recommendations-service

Or use port-forwarding (or: ./scripts/rmctl.sh access):
  kubectl port-forward -n $NAMESPACE svc/ui-service 3000:80
  kubectl port-forward -n $NAMESPACE svc/recipes-manager-service 8080:8080
  kubectl port-forward -n $NAMESPACE svc/recommendations-service 5001:5000
EOF
}

# --- commands ---------------------------------------------------------------

cmd_start() {
    local clean=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --clean) clean=true; shift ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'start': $1" ;;
        esac
    done

    if $clean; then
        log "Deleting existing minikube cluster (--clean)"
        minikube delete --all --purge || true
    fi

    log "Starting minikube (podman driver, containerd runtime)"
    minikube config set rootless true
    minikube start --driver podman --container-runtime=containerd

    log "Enabling ingress addon"
    minikube addons enable ingress
    kubectl -n "$CONTROLLER_NAMESPACE" rollout status "deployment/$CONTROLLER_SERVICE" --timeout=120s
    # Limit to one nginx worker to avoid exhausting the podman container's process limit
    kubectl -n "$CONTROLLER_NAMESPACE" patch configmap "$CONTROLLER_SERVICE" \
        --type merge -p '{"data":{"worker-processes":"1"}}'
    kubectl -n "$CONTROLLER_NAMESPACE" rollout restart "deployment/$CONTROLLER_SERVICE"
    kubectl -n "$CONTROLLER_NAMESPACE" rollout status "deployment/$CONTROLLER_SERVICE" --timeout=120s

    log "Enabling registry addon"
    minikube addons enable registry
}

cmd_build() {
    local tag=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --tag) tag="$2"; shift 2 ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'build': $1" ;;
        esac
    done
    tag="${tag:-$TAG_PREFIX$(date +%Y%m%d-%H%M%S)}"

    log "Building all service images with tag: $tag"

    log "Building UI image"
    (cd "$REPO_ROOT/recipes-manager-ui" && ./scripts/docker.sh build --type dev --tag "$tag" --skip-validation)

    log "Building backend image"
    (cd "$REPO_ROOT/recipes-manager" && TAG="$tag" make docker-dev)

    log "Building recommender image"
    # The recommender Makefile does not support custom tags → build directly
    (cd "$REPO_ROOT/recipes-manager-recommender" \
        && $DOCKER build -t "ottenwbe/recipes-manager-recommender:$tag" .)

    log "Build complete. All images tagged: $tag"
    echo "Next: ./scripts/rmctl.sh load $tag   (or use ./scripts/rmctl.sh up)"
}

cmd_load() {
    local tag=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --tag) tag="$2"; shift 2 ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'load': $1" ;;
        esac
    done
    tag="${tag:-$(latest_local_tag)}"
    [ -n "$tag" ] || die "No local ${TAG_PREFIX}* images found. Run './scripts/rmctl.sh build' first."

    log "Loading images with tag $tag into minikube"
    local svc ref localhost_ref
    for svc in "${SERVICES[@]}"; do
        ref="$(image_ref "$svc" "$tag")"
        # Tag the image with localhost/ prefix for local registry access
        localhost_ref="localhost/ottenwbe/${svc}:${tag}"
        log "Tagging $ref as $localhost_ref"
        $DOCKER tag "$ref" "$localhost_ref"
        log "Loading $localhost_ref"
        $DOCKER save "$localhost_ref" | minikube image load -
        # Also load the original reference for compatibility
        log "Loading $ref"
        $DOCKER save "$ref" | minikube image load -
    done
    log "All images loaded into minikube."
}

cmd_deploy() {
    local tag="" no_keycloak_flag=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --no-keycloak|--skip-keycloak) no_keycloak_flag=true; shift ;;
            -h|--help) usage; return 0 ;;
            -*) die "Unknown option for 'deploy': $1" ;;
            *) tag="$1"; shift ;;
        esac
    done

    # Default: deploy Keycloak unless --no-keycloak is specified
    if ! $no_keycloak_flag; then
        DEPLOY_TEST_KEYCLOAK=true
    else
        DEPLOY_TEST_KEYCLOAK=false
        # When skipping Keycloak, use non-Keycloak values if not already set
        if [ -z "$DEV_VALUES" ]; then
            DEV_VALUES="$APP_CHART/values-development.yaml.example"
        fi
    fi
    DEV_VALUES="${DEV_VALUES:-$APP_CHART/values-keycloak-dev.yaml}"

    tag="${tag:-$(latest_minikube_tag)}"
    [ -n "$tag" ] || die "No ${TAG_PREFIX}* images found in minikube. Run './scripts/rmctl.sh load' first (or pass a tag)."
    
    # Ensure required secrets exist
    cmd_ensure_secrets

    log "Verifying images for tag $tag in minikube"
    local images svc
    images="$(minikube image ls)"
    for svc in "${SERVICES[@]}"; do
        if ! printf '%s\n' "$images" | grep -q "ottenwbe/$svc:$tag"; then
            die "Missing image in minikube: ottenwbe/$svc:$tag (run './scripts/rmctl.sh load $tag')"
        fi
        log "  found ottenwbe/$svc:$tag"
    done

    log "Deploying with Helm (tag: $tag, values: $DEV_VALUES)"
    local keycloak_values_args=()
    if [ -f "$KEYCLOAK_LOCAL_VALUES" ]; then
        keycloak_values_args=(-f "$KEYCLOAK_LOCAL_VALUES")
    fi

    # Keycloak first, since the backend depends on it
    if [ "$DEPLOY_TEST_KEYCLOAK" = "true" ]; then
        log "Deploying test Keycloak (release: $KEYCLOAK_RELEASE_NAME)"
        helm upgrade "$KEYCLOAK_RELEASE_NAME" "$KEYCLOAK_CHART" \
            --namespace "$NAMESPACE" \
            --create-namespace \
            --install \
            --wait \
            --timeout 10m \
            ${keycloak_values_args[@]+"${keycloak_values_args[@]}"}
    fi

    log "Deploying application (release: $RELEASE_NAME)"
    local app_values_args=(-f "$DEV_VALUES")
    # oauth2-proxy is mandatory for the recommender service
    local oauth2_proxy_values="$APP_CHART/values-oauth2-proxy.yaml"
    if [ -f "$oauth2_proxy_values" ]; then
        app_values_args+=(-f "$oauth2_proxy_values")
        log "  including oauth2-proxy values from $oauth2_proxy_values"
    fi
    
    # If skipping Keycloak, disable Keycloak and oauth2-proxy dependencies
    if [ "$DEPLOY_TEST_KEYCLOAK" = "false" ]; then
        log "  disabling Keycloak and oauth2-proxy (not deploying Keycloak)"
        app_values_args+=("--set" "oauth2Proxy.enabled=false")
        app_values_args+=("--set" "keycloak.enabled=false")
    fi
    
    # Determine the image registry to use
    # For local development, use localhost to pull from minikube's local registry
    local registry="localhost"
    helm upgrade "$RELEASE_NAME" "$APP_CHART" \
        --namespace "$NAMESPACE" \
        --create-namespace \
        --install \
        --wait \
        --timeout 5m \
        --set image.registry="$registry" \
        --set ui.image.tag="$tag" \
        --set recipesManager.image.tag="$tag" \
        --set recommender.image.tag="$tag" \
        "${app_values_args[@]}"

    print_access_info
}

cmd_restart() {
    local deployment
    for deployment in recipe-manager recipes-manager-ui-app recipes-recommendation-app; do
        log "Restarting deployment/$deployment"
        kubectl rollout restart "deployment.apps/$deployment" --namespace "$NAMESPACE"
    done
}

cmd_delete() {
    local keep_keycloak=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --keep-keycloak) keep_keycloak=true; shift ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'delete': $1" ;;
        esac
    done

    if helm status "$RELEASE_NAME" -n "$NAMESPACE" >/dev/null 2>&1; then
        log "Uninstalling app release $RELEASE_NAME"
        helm uninstall "$RELEASE_NAME" -n "$NAMESPACE"
    else
        log "App release $RELEASE_NAME is not installed"
    fi

    if ! $keep_keycloak; then
        if helm status "$KEYCLOAK_RELEASE_NAME" -n "$NAMESPACE" >/dev/null 2>&1; then
            log "Uninstalling Keycloak release $KEYCLOAK_RELEASE_NAME"
            helm uninstall "$KEYCLOAK_RELEASE_NAME" -n "$NAMESPACE"
        else
            log "Keycloak release $KEYCLOAK_RELEASE_NAME is not installed"
        fi
    fi
}

cmd_status() {
    log "Minikube"
    minikube status || true
    echo
    log "Helm releases"
    helm list -n "$NAMESPACE" || true
    echo
    log "Kubernetes resources"
    kubectl -n "$NAMESPACE" get pods,svc,ingress
}

cmd_logs() {
    local service="" follow=false
    while [ $# -gt 0 ]; do
        case "$1" in
            -f|--follow) follow=true; shift ;;
            -h|--help) usage; return 0 ;;
            -*) die "Unknown option for 'logs': $1" ;;
            *)
                if [ -z "$service" ]; then service="$1"; else die "Unexpected argument: $1"; fi
                shift ;;
        esac
    done

    local target
    case "$service" in
        ui)                      target="deployment/recipes-manager-ui-app" ;;
        backend|api)             target="deployment/recipe-manager" ;;
        recommender|recommendation) target="deployment/recipes-recommendation-app" ;;
        keycloak)                target="statefulset/keycloak" ;;
        db|database|mongo)       target="deployment/recipes-manager-database" ;;
        "") die "Usage: ./scripts/rmctl.sh logs <ui|backend|recommender|keycloak|db> [-f]" ;;
        *) die "Unknown service: $service (use ui|backend|recommender|keycloak|db)" ;;
    esac

    local args=(--tail=100)
    if $follow; then
        args+=(-f)
    fi
    kubectl -n "$NAMESPACE" logs "$target" "${args[@]}"
}

cmd_access() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --port) INGRESS_PORT="$2"; shift 2 ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'access': $1" ;;
        esac
    done

    if ! kubectl -n "$NAMESPACE" get ingress "$INGRESS_NAME" >/dev/null 2>&1; then
        die "Ingress '$INGRESS_NAME' not found in namespace '$NAMESPACE'. Deploy first (./scripts/rmctl.sh deploy)."
    fi
    kubectl -n "$CONTROLLER_NAMESPACE" rollout status "deployment/$CONTROLLER_SERVICE" --timeout=30s

    local pids=()
    cleanup() {
        if [ ${#pids[@]} -gt 0 ]; then
            kill "${pids[@]}" 2>/dev/null || true
        fi
    }
    trap cleanup INT TERM

    log "Forwarding app ingress to http://localhost:$INGRESS_PORT"
    kubectl -n "$CONTROLLER_NAMESPACE" port-forward --address 127.0.0.1 \
        "service/$CONTROLLER_SERVICE" "$INGRESS_PORT:80" &
    pids+=($!)

    if kubectl -n "$NAMESPACE" get svc/keycloak >/dev/null 2>&1; then
        log "Forwarding Keycloak to http://localhost:$KEYCLOAK_PORT/auth/realms/recipes"
        kubectl -n "$NAMESPACE" port-forward --address 127.0.0.1 \
            service/keycloak "$KEYCLOAK_PORT:8080" &
        pids+=($!)
    fi

    cat <<EOF

Available URLs (keep this process running):
  UI:           http://localhost:$INGRESS_PORT/
  API:          http://localhost:$INGRESS_PORT/api/v1/recipes
  Recommender:  http://localhost:$INGRESS_PORT/api/v1/recommendation/health
  Swagger:      http://localhost:$INGRESS_PORT/swagger/index.html
EOF
    if kubectl -n "$NAMESPACE" get svc/keycloak >/dev/null 2>&1; then
        echo "  Keycloak:        http://localhost:$KEYCLOAK_PORT/auth/realms/recipes"
        echo
        echo "Note: OAuth redirect URLs from the backend may use the internal service name."
        echo "      When redirected, replace 'keycloak:8080' with 'localhost:$KEYCLOAK_PORT' in the browser."
    fi
    echo
    echo "Press Ctrl-C to stop."

    wait
}

cmd_up() {
    local no_keycloak_flag=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --no-keycloak|--skip-keycloak) no_keycloak_flag=true; shift ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'up': $1" ;;
        esac
    done

    local tag="$TAG_PREFIX$(date +%Y%m%d-%H%M%S)"
    cmd_start
    cmd_build --tag "$tag"
    cmd_load --tag "$tag"
    cmd_ensure_secrets
    cmd_write_values --tag "$tag"
    
    # Pass --no-keycloak flag through to cmd_deploy if specified
    if $no_keycloak_flag; then
        cmd_deploy "$tag" --no-keycloak
    else
        cmd_deploy "$tag"
    fi
}

cmd_update() {
    local tag="" no_keycloak_flag=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --tag) tag="$2"; shift 2 ;;
            --no-keycloak|--skip-keycloak) no_keycloak_flag=true; shift ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'update': $1" ;;
        esac
    done

    # Generate tag if not provided
    tag="${tag:-$TAG_PREFIX$(date +%Y%m%d-%H%M%S)}"
    
    log "Updating deployment with new images (tag: $tag)"
    cmd_build --tag "$tag"
    cmd_load --tag "$tag"
    cmd_ensure_secrets
    cmd_write_values --tag "$tag"
    
    # Deploy with the new tag, passing --no-keycloak if specified
    if $no_keycloak_flag; then
        cmd_deploy "$tag" --no-keycloak
    else
        cmd_deploy "$tag"
    fi
}

cmd_clean() {
    local deep=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --deep) deep=true; shift ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'clean': $1" ;;
        esac
    done

    log "Removing development images from minikube"
    minikube image ls 2>/dev/null | grep -E "$DEV_IMAGE_RE" | while read -r image; do
        minikube image rm "$image" || true
    done

    log "Removing development images locally"
    $DOCKER images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null \
        | grep -E "$DEV_IMAGE_RE" | while read -r image; do
        $DOCKER rmi "$image" || true
    done

    if $deep; then
        log "Cleaning UI node_modules"
        rm -rf "$REPO_ROOT/recipes-manager-ui/node_modules"
        log "Cleaning recommender Python caches"
        rm -rf "$REPO_ROOT/recipes-manager-recommender/__pycache__" \
               "$REPO_ROOT/recipes-manager-recommender/analyzer/__pycache__"
        log "Cleaning backend build artifacts"
        rm -f "$REPO_ROOT/recipes-manager/recipes-manager"
    fi

    log "Environment cleaned."
}

cmd_cleanup_accounts() {
    local dry_run=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --dry-run) dry_run=true; shift ;;
            --namespace) NAMESPACE="$2"; shift 2 ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'cleanup-accounts': $1" ;;
        esac
    done

    log "Cleaning up duplicate accounts in namespace $NAMESPACE (dry run: $dry_run)"

    # Dedupe server-side in mongosh: group accounts by email, keep the oldest
    # (smallest) ObjectId per email, delete the rest.
    kubectl -n "$NAMESPACE" exec deployment/recipes-manager-database -- \
        mongosh accounts --quiet --eval "
var dryRun = ${dry_run};
var groups = db.accounts.aggregate([
  { \$group: { _id: '\$name', ids: { \$push: '\$_id' } } },
  { \$match: { 'ids.1': { \$exists: true } } }
]).toArray();
if (groups.length === 0) {
  print('No duplicate accounts found.');
}
groups.forEach(function (g) {
  g.ids.sort();
  var keep = g.ids[0];
  var del = g.ids.slice(1);
  print('Duplicates for ' + g._id + ': keeping ' + keep +
        ', deleting ' + del.length + ' account(s)' + (dryRun ? ' (dry run)' : ''));
  if (!dryRun) {
    db.accounts.deleteMany({ _id: { \$in: del } });
  }
});
"
}

cmd_write_values() {
    local tag="" output_file=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --tag) tag="$2"; shift 2 ;;
            --output) output_file="$2"; shift 2 ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'write-values': $1" ;;
        esac
    done

    tag="${tag:-$(latest_local_tag)}"
    [ -n "$tag" ] || die "No local ${TAG_PREFIX}* images found. Run './scripts/rmctl.sh build' first."

    output_file="${output_file:-$APP_CHART/values-generated.yaml}"
    
    log "Writing Helm values to $output_file (tag: $tag)"
    
    generate_values_yaml "$tag" > "$output_file"
    
    log "Values file written: $output_file"
    log "To deploy with these values: helm upgrade --install -f $output_file ..."
}

cmd_print_values() {
    local tag=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --tag) tag="$2"; shift 2 ;;
            -h|--help) usage; return 0 ;;
            *) die "Unknown option for 'print-values': $1" ;;
        esac
    done

    tag="${tag:-$(latest_local_tag)}"
    [ -n "$tag" ] || die "No local ${TAG_PREFIX}* images found. Run './scripts/rmctl.sh build' first."

    generate_values_yaml "$tag"
}

# --- dispatch ---------------------------------------------------------------

main() {
    local command="${1:-help}"
    if [ $# -gt 0 ]; then
        shift
    fi
    case "$command" in
        start)             cmd_start "$@" ;;
        build)             cmd_build "$@" ;;
        load)              cmd_load "$@" ;;
        deploy)            cmd_deploy "$@" ;;
        update)            cmd_update "$@" ;;
        restart)           cmd_restart "$@" ;;
        delete|uninstall)  cmd_delete "$@" ;;
        status)            cmd_status "$@" ;;
        logs)              cmd_logs "$@" ;;
        access)            cmd_access "$@" ;;
        up)                cmd_up "$@" ;;
        clean)             cmd_clean "$@" ;;
        cleanup-accounts)  cmd_cleanup_accounts "$@" ;;
        write-values)      cmd_write_values "$@" ;;
        print-values)      cmd_print_values "$@" ;;
        help|-h|--help)    usage ;;
        *)
            printf 'Unknown command: %s\n\n' "$command" >&2
            usage >&2
            exit 1
            ;;
    esac
}

main "$@"