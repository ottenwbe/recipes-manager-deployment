# Feature: Access Control and Recipe Visibility (Deployment)

## Overview

This document describes the deployment configuration and considerations for the new access control system that:
1. **Restricts recipe access to authenticated users only**
2. **Enforces ownership-based permissions**
3. **Supports public/private recipe visibility**

This document complements the design documents in:
- `recipes-manager/design/FEATURE_ACCESS_CONTROL.md` (Backend)
- `recipes-manager-ui/design/FEATURE_ACCESS_CONTROL.md` (Frontend)

---

## Configuration Changes

### Phase 1: Authentication-Required Access

#### Backend Configuration

**Environment Variables:**

```yaml
# Enable authentication requirement for read operations
RECIPES_MANAGER_SECURITY_REQUIRE_AUTH_FOR_READ: "true"

# Keycloak must be enabled for Phase 1
RECIPES_MANAGER_KEYCLOAK_ENABLED: "true"

# Keycloak configuration (unchanged)
RECIPES_MANAGER_KEYCLOAK_ADDRESS: "http://keycloak:8080/auth/realms/recipes"
RECIPES_MANAGER_KEYCLOAK_EXTERNAL_ADDRESS: "http://127.0.0.1:32173/auth/realms/recipes"
RECIPES_MANAGER_KEYCLOAK_CLIENTID: "recipes-manager"
RECIPES_MANAGER_KEYCLOAK_HOST: "http://localhost:8080"

# CORS configuration (for local development)
RECIPES_MANAGER_HTML_CORS_ORIGIN: "http://localhost:3000,http://127.0.0.1:3000"
```

**Config File (`recipes-manager-config.yml`):**

```yaml
security:
  requireAuthenticationForRead: true  # NEW - Phase 1
  allowUnauthenticatedWrites: false   # EXISTING

keycloak:
  enabled: true                      # EXISTING
  address: "http://keycloak:8080/auth/realms/recipes"  # EXISTING
  externalAddress: "http://127.0.0.1:32173/auth/realms/recipes"  # EXISTING
  clientID: "recipes-manager"       # EXISTING
  host: "http://localhost:8080"     # EXISTING

html:
  address: ":8080"
  cors:
    origin: "http://localhost:3000,http://127.0.0.1:3000"
```

#### Helm Values Configuration

**File:** `charts/recipe-manager/values-keycloak-dev.yaml`

```yaml
recipesManager:
  config:
    log: debug
    # Add security configuration
    security:
      requireAuthenticationForRead: true
```

**Note:** The actual security configuration will be handled through environment variables or the config file mounted from the ConfigMap.

#### Keycloak Configuration

**Realm Configuration:**

The Keycloak realm must have:
1. **Client:** `recipes-manager`
2. **Valid Redirect URIs:**
   - `http://localhost:8080/*`
   - `http://127.0.0.1:8080/*`
   - `http://localhost:3000/*`
   - `http://127.0.0.1:3000/*`
3. **Web Origins:**
   - `http://localhost:3000`
   - `http://127.0.0.1:3000`

**User Configuration:**
- At least one test user with email verification
- User must be in the `recipes` realm

---

### Phase 2: Recipe Visibility

#### Backend Configuration

**No new configuration required** - Visibility is handled at the application level.

**Optional Configuration:**

```yaml
# Default visibility for new recipes
RECIPES_MANAGER_DEFAULT_VISIBILITY: "public"
```

#### Database Migration

**MongoDB:**

The recipes collection needs a new field `visibility` with:
- Type: String
- Default: `"public"`
- Index: Optional (for filtering)

**Migration Options:**

1. **Application Migration (Recommended):**
   - Backend checks if field exists on startup
   - Adds field with default value if missing
   - No database downtime

2. **MongoDB Migration Script:**
   ```javascript
   // Run in MongoDB shell
   db.recipes.updateMany(
     { visibility: { $exists: false } },
     { $set: { visibility: "public" } }
   );
   ```

3. **Schema Update:**
   - Modify MongoDB schema to add field with default
   - Requires MongoDB 4.2+ for default values

---

## Deployment Strategy

### Phase 1: Authentication-Required

#### Step 1: Backend Deployment

```bash
# Build and deploy backend with Phase 1 changes
cd /home/chii/workspace/recipes-manager-comb/recipes-manager

# Build Docker image
TAG="development-YYYYMMDD-HHMMSS"
podman build -t ottenwbe/recipes-manager:$TAG .

# Load into minikube
podman save ottenwbe/recipes-manager:$TAG | minikube image load -

# Deploy with Helm (Feature Flag DISABLED)
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-deployment
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set recipesManager.image.tag=$TAG \
  --set recipesManager.config.security.requireAuthenticationForRead=false \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Verify backend works
kubectl -n test-recipes-manager logs deployment/recipe-manager
```

#### Step 2: Enable Feature Flag

```bash
# Update Helm values to enable authentication requirement
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set recipesManager.config.security.requireAuthenticationForRead=true \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Restart backend pods
kubectl -n test-recipes-manager rollout restart deployment/recipe-manager

# Verify authentication is enforced
kubectl -n test-recipes-manager exec -it <backend-pod> -- curl -i http://localhost:8080/api/v1/recipes
# Should return 401 or 403
```

#### Step 3: Frontend Deployment

```bash
# Build and deploy frontend with Phase 1 changes
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-ui

# Build Docker image
TAG="development-YYYYMMDD-HHMMSS"
podman build -t ottenwbe/recipes-manager-ui:$TAG .

# Load into minikube
podman save ottenwbe/recipes-manager-ui:$TAG | minikube image load -

# Deploy with Helm
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-deployment
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set ui.image.tag=$TAG \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Verify frontend redirects to login
# Access http://localhost:3000 in browser
# Should redirect to /login
```

#### Step 4: Integration Testing

```bash
# Test unauthenticated access
curl -i http://<minikube-ip>:<node-port>/api/v1/recipes
# Should return 401 or 403

# Test authenticated access (via browser)
# 1. Access UI at http://localhost:3000
# 2. Should redirect to Keycloak login
# 3. Login with test user
# 4. Should redirect back to /recipes
# 5. Should see recipes

# Test login flow
# 1. Access http://localhost:3000/login
# 2. Click "Login with Keycloak"
# 3. Authenticate
# 4. Should redirect to /recipes
# 5. Should see recipes

# Test protected routes
# 1. Direct access to http://localhost:3000/my-recipes
# 2. Should redirect to /login?returnTo=/my-recipes
```

### Phase 2: Recipe Visibility

#### Step 1: Backend Deployment

```bash
# Build and deploy backend with Phase 2 changes
cd /home/chii/workspace/recipes-manager-comb/recipes-manager

# Build Docker image
TAG="development-YYYYMMDD-HHMMSS"
podman build -t ottenwbe/recipes-manager:$TAG .

# Load into minikube
podman save ottenwbe/recipes-manager:$TAG | minikube image load -

# Deploy with Helm
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-deployment
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set recipesManager.image.tag=$TAG \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Verify visibility field is added
kubectl -n test-recipes-manager logs deployment/recipe-manager | grep "visibility"
```

#### Step 2: Database Migration

```bash
# Option 1: Let application handle it (recommended)
# No action needed - backend adds field on first access

# Option 2: Manual migration
kubectl -n test-recipes-manager exec -it <mongodb-pod> -- mongosh

# In MongoDB shell:
use recipes-manager

db.recipes.updateMany(
  { visibility: { $exists: false } },
  { $set: { visibility: "public" } }
);

# Verify migration
db.recipes.findOne()
```

#### Step 3: Frontend Deployment

```bash
# Build and deploy frontend with Phase 2 changes
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-ui

# Build Docker image
TAG="development-YYYYMMDD-HHMMSS"
podman build -t ottenwbe/recipes-manager-ui:$TAG .

# Load into minikube
podman save ottenwbe/recipes-manager-ui:$TAG | minikube image load -

# Deploy with Helm
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-deployment
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set ui.image.tag=$TAG \
  -f charts/recipe-manager/values-keycloak-dev.yaml
```

#### Step 4: Integration Testing

```bash
# Test visibility functionality
# 1. Login as User A
# 2. Create a public recipe
# 3. Create a private recipe
# 4. Verify User A can see both recipes

# 5. Login as User B (or in different browser)
# 6. Verify User B can see User A's public recipe
# 7. Verify User B CANNOT see User A's private recipe

# Test ownership
# 1. Login as User A
# 2. Create a recipe
# 3. Try to edit User B's recipe
# 4. Should get 403 error

# Test visibility toggle
# 1. Login as User A
# 2. Create a recipe
# 3. Change visibility from public to private
# 4. Verify recipe is now private
# 5. Change back to public
# 6. Verify recipe is now public
```

---

## Helm Chart Changes

### ConfigMap Updates

**File:** `charts/recipe-manager/templates/recipes-manager-config-map.yml`

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: recipes-manager-config
data:
  recipes-manager-config.yml: |
    recipeDB:
      host: mongodb://db-service:{{ .Values.db.port | default "27017" }}
    html:
      address: ":{{ .Values.recipesManager.port | default "8080" }}"
      cors:
        origin: {{ .Values.html.cors.origin | default "*" | quote }}
    log:
      level: {{ .Values.recipesManager.config.log | default "debug" }}
    drive:
      enabled: false
    security:
      {{- if .Values.recipesManager.config.security }}
      requireAuthenticationForRead: {{ .Values.recipesManager.config.security.requireAuthenticationForRead | default false }}
      allowUnauthenticatedWrites: {{ .Values.recipesManager.config.security.allowUnauthenticatedWrites | default false }}
      {{- else }}
      requireAuthenticationForRead: false
      allowUnauthenticatedWrites: false
      {{- end }}
    keycloak:
      enabled: {{ .Values.keycloak.enabled | default false }}
      address: {{ .Values.keycloak.address | quote }}
      {{- if .Values.keycloak.externalAddress }}
      externalAddress: {{ .Values.keycloak.externalAddress | quote }}
      {{- end }}
      clientID: "{{ .Values.keycloak.clientID | default "recipes-manager" }}"
      host: "{{ .Values.keycloak.host | default "localhost" }}"
```

### Deployment Updates

**File:** `charts/recipe-manager/templates/recipes-manager-deployment.yaml`

**No changes required** - The configuration is already passed via the ConfigMap.

---

## Configuration Profiles

### Development Profile (Current)

**File:** `charts/recipe-manager/values-development.yaml`

**Changes:**
```yaml
# Add security configuration (initially disabled)
recipesManager:
  config:
    log: debug
    security:
      requireAuthenticationForRead: false  # Disabled by default for backward compatibility
```

### Keycloak Development Profile

**File:** `charts/recipe-manager/values-keycloak-dev.yaml`

**Changes:**
```yaml
recipesManager:
  config:
    log: debug
    security:
      requireAuthenticationForRead: true  # Enabled for Keycloak testing
```

### Test Local Profile

**File:** `charts/recipe-manager/values-test-local.yaml`

**Changes:**
```yaml
# Keep authentication disabled for local testing without Keycloak
keycloak:
  enabled: false

recipesManager:
  config:
    security:
      requireAuthenticationForRead: false
      allowUnauthenticatedWrites: true  # Allow writes in dev mode
```

---

## Testing Deployment

### Local Testing with Keycloak

```bash
# Start minikube
minikube start

# Deploy Keycloak (if not already deployed)
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-deployment
helm upgrade test-keycloak charts/keycloak-test \
  --namespace test-recipes-manager \
  --install \
  -f charts/keycloak-test/values-local.yaml

# Set up port-forward for Keycloak
kubectl -n test-recipes-manager port-forward svc/keycloak 32173:8080 &

# Deploy backend and frontend with Phase 1 changes
# (See deployment steps above)

# Access the application
# UI: http://localhost:3000
# Should redirect to Keycloak login: http://localhost:32173
```

### Testing Without Keycloak

```bash
# Use values-test-local.yaml which has Keycloak disabled
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --install \
  -f charts/recipe-manager/values-test-local.yaml

# Access the application
# UI: http://localhost:3000
# Should allow access without login (dev mode)
```

---

## Monitoring and Observability

### Logs to Monitor

**Backend:**
```bash
# Authentication errors
kubectl -n test-recipes-manager logs deployment/recipe-manager | grep -i "unauthorized\|forbidden\|auth"

# Ownership errors
kubectl -n test-recipes-manager logs deployment/recipe-manager | grep -i "ownership\|owner"

# Visibility errors
kubectl -n test-recipes-manager logs deployment/recipe-manager | grep -i "visibility\|private\|public"
```

**Keycloak:**
```bash
kubectl -n test-recipes-manager logs statefulset/keycloak | grep -i "error\|fail\|exception"
```

**Frontend:**
```bash
# Check browser console for:
# - Redirect loops
# - Authentication errors
# - 401/403 responses
```

### Metrics

**Backend Metrics:**
- Authentication success/failure rates
- 401/403 response counts
- Recipe access patterns (public vs private)

**Frontend Metrics:**
- Login success/failure rates
- Redirect counts
- Error rates

---

## Rollback Plan

### Phase 1 Rollback

If issues arise with authentication-required access:

```bash
# Option 1: Disable feature flag
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set recipesManager.config.security.requireAuthenticationForRead=false \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Option 2: Revert to previous backend version
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set recipesManager.image.tag=<previous-tag> \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Option 3: Revert to previous frontend version
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set ui.image.tag=<previous-tag> \
  -f charts/recipe-manager/values-keycloak-dev.yaml
```

### Phase 2 Rollback

If issues arise with recipe visibility:

```bash
# Option 1: Revert backend
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set recipesManager.image.tag=<previous-tag> \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Option 2: Revert frontend
helm upgrade test-recipes-manager charts/recipe-manager \
  --namespace test-recipes-manager \
  --set ui.image.tag=<previous-tag> \
  -f charts/recipe-manager/values-keycloak-dev.yaml

# Note: No database rollback needed
# The visibility field is additive with a default value
```

---

## Scaling Considerations

### Performance

**Authentication:**
- Token validation adds overhead
- Token refresh adds overhead
- Consider caching validated tokens

**Visibility Filtering:**
- Database queries must filter by visibility
- Consider indexes on `visibility` and `owner` fields
- Consider query optimization

### Resource Usage

**Memory:**
- Additional fields add minimal memory overhead
- Token caching may increase memory usage

**CPU:**
- Token validation is CPU-intensive
- Visibility filtering adds CPU overhead

**Database:**
- Additional index on `visibility` field
- Query complexity increases

### Horizontal Scaling

**Stateless:**
- Authentication middleware is stateless
- Token validation is stateless
- Can scale horizontally

**Session Storage:**
- Tokens stored in cookies (client-side)
- No server-side session storage
- Easy to scale

---

## Security Considerations

### Token Security

1. **Token Storage:**
   - HTTP-only cookies (prevents XSS)
   - Secure cookies (HTTPS only)
   - SameSite cookies (prevents CSRF)

2. **Token Validation:**
   - Always validate on backend
   - Never trust frontend state
   - Validate issuer, audience, signature

3. **Token Refresh:**
   - Use refresh tokens for long sessions
   - Short access token lifetime (12 hours)
   - Long refresh token lifetime (30 days)

### Access Control

1. **Ownership:**
   - Always verify on backend
   - Use atomic operations
   - Never bypass checks

2. **Visibility:**
   - Always enforce on backend
   - Never expose private recipes
   - Use database-level filtering

3. **Error Messages:**
   - Generic messages to frontend
   - Detailed messages in logs
   - Prevent information leakage

### Network Security

1. **CORS:**
   - Configure properly for local development
   - Restrict to UI origins in production

2. **HTTPS:**
   - Required for cookies
   - Required for Keycloak

3. **Firewall Rules:**
   - Restrict backend access
   - Restrict database access

---

## Troubleshooting Guide

### Common Issues

#### Issue 1: "id token issued by a different provider"

**Symptom:**
```
level=error msg="oidc: id token issued by a different provider, expected \"http://keycloak:8080/auth/realms/recipes\" got \"http://127.0.0.1:32173/auth/realms/recipes\""
```

**Cause:**
- Backend is not configured with `externalAddress`
- Keycloak is issuing tokens with external URL

**Solution:**
1. Check backend configuration:
   ```bash
   kubectl -n test-recipes-manager get configmap recipes-manager-config -o yaml
   ```
2. Verify `externalAddress` is set:
   ```yaml
   keycloak:
     externalAddress: "http://127.0.0.1:32173/auth/realms/recipes"
   ```
3. If missing, redeploy with correct values file

#### Issue 2: Redirect Loop

**Symptom:**
- Browser redirects between /login and /recipes repeatedly

**Cause:**
- Authentication state mismatch
- Token validation failing

**Solution:**
1. Check browser cookies:
   - Are `token` and `refreshToken` cookies present?
   - Are they valid?
2. Check backend logs:
   ```bash
   kubectl -n test-recipes-manager logs deployment/recipe-manager | grep -i "token\|auth"
   ```
3. Check Keycloak logs:
   ```bash
   kubectl -n test-recipes-manager logs statefulset/keycloak
   ```
4. Clear browser cookies and retry

#### Issue 3: 403 Forbidden on Recipe Access

**Symptom:**
- User logs in but gets 403 on /recipes

**Cause:**
- Token is valid but user doesn't have permission
- Ownership check failing

**Solution:**
1. Check backend logs:
   ```bash
   kubectl -n test-recipes-manager logs deployment/recipe-manager | grep -i "forbidden\|403"
   ```
2. Verify user has valid account in database:
   ```bash
   kubectl -n test-recipes-manager exec -it <mongodb-pod> -- mongosh
   use recipes-manager
   db.accounts.find()
   ```
3. Check token claims:
   - Decode JWT at https://jwt.io
   - Verify `email_verified` is true
   - Verify `iss` matches expected issuer

#### Issue 4: Cannot See Any Recipes

**Symptom:**
- User logs in but sees no recipes

**Cause:**
- No public recipes exist
- User has no recipes
- Visibility filtering too restrictive

**Solution:**
1. Check if recipes exist:
   ```bash
   kubectl -n test-recipes-manager exec -it <mongodb-pod> -- mongosh
   use recipes-manager
   db.recipes.count()
   ```
2. Check if any recipes are public:
   ```bash
   db.recipes.count({ visibility: "public" })
   ```
3. Check if user has private recipes:
   ```bash
   # Get user's account ID
   db.accounts.findOne({ name: "user@example.com" })
   
   # Check user's recipes
   db.recipes.count({ owner: ObjectId("...") })
   ```
4. Create a public recipe as a test

---

## FAQ

### Q: Can I test this locally without minikube?

**A:** Yes, but you need:
1. MongoDB running locally
2. Keycloak running locally
3. Backend configured to use local Keycloak
4. Frontend configured to use local backend

**Commands:**
```bash
# Start MongoDB
mongod --dbpath /data/db

# Start Keycloak (using Docker)
docker run -p 8081:8080 -e KEYCLOAK_ADMIN=admin -e KEYCLOAK_ADMIN_PASSWORD=admin quay.io/keycloak/keycloak:26.0.0 start-dev

# Configure Keycloak realm and client
# (See Keycloak documentation)

# Start backend
cd /home/chii/workspace/recipes-manager-comb/recipes-manager
RECIPES_MANAGER_SECURITY_REQUIRE_AUTH_FOR_READ=true \
RECIPES_MANAGER_KEYCLOAK_ENABLED=true \
RECIPES_MANAGER_KEYCLOAK_ADDRESS=http://localhost:8081/auth/realms/recipes \
RECIPES_MANAGER_MONGODB_HOST=mongodb://localhost:27017 \
./recipes-manager

# Start frontend
cd /home/chii/workspace/recipes-manager-comb/recipes-manager-ui
npm run dev
```

### Q: How do I add a test user?

**A:** In Keycloak admin console:
1. Go to Users
2. Click "Add user"
3. Set username (email)
4. Go to Credentials tab
5. Set password
6. Disable "Temporary" option
7. Save

### Q: How do I verify the configuration is correct?

**A:** Check the backend configuration:
```bash
kubectl -n test-recipes-manager exec -it <backend-pod> -- cat /etc/recipes-manager/recipes-manager-config.yml
```

Check the environment variables:
```bash
kubectl -n test-recipes-manager exec -it <backend-pod> -- env | grep -i "recipes\|keycloak\|security"
```

### Q: How do I access Keycloak admin console?

**A:**
```bash
# Port-forward to Keycloak
kubectl -n test-recipes-manager port-forward svc/keycloak 8081:8080

# Access admin console at:
# http://localhost:8081/admin

# Credentials are in the secret:
kubectl -n test-recipes-manager get secret keycloak-admin-credentials -o jsonpath='{.data.username}' | base64 -d
kubectl -n test-recipes-manager get secret keycloak-admin-credentials -o jsonpath='{.data.password}' | base64 -d
```

### Q: How do I check if authentication is working?

**A:**
```bash
# Get a test token (if you have one)
TOKEN=<your-token>

# Test with curl
curl -H "Cookie: token=$TOKEN" http://<backend-service>:8080/api/v1/auth/status

# Or test without token (should fail)
curl http://<backend-service>:8080/api/v1/recipes
# Should return 401 or 403
```

---

## Summary

This document outlines the deployment configuration and strategy for implementing authentication-required access and recipe visibility features.

**Key Points:**
1. Phase 1 can be enabled via configuration flag
2. Phase 2 requires database field addition
3. Both phases are backward compatible
4. Rollback is simple (revert images)
5. Testing is essential at each phase

**Files Modified:**
- `charts/recipe-manager/values-keycloak-dev.yaml` - Image tags, security config
- `charts/recipe-manager/templates/recipes-manager-config-map.yml` - Security config in ConfigMap

**Files Created:**
- `design/FEATURE_ACCESS_CONTROL.md` - This document

**Dependencies:**
- Backend implementation (Phase 1 and Phase 2)
- Frontend implementation (Phase 1 and Phase 2)
- Keycloak configuration
