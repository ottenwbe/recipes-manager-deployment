# Account Duplication Prevention and Cleanup

## Overview

This document describes how to prevent and clean up duplicate user accounts that can occur when Keycloak is redeployed in development environments.

## The Problem

When Keycloak is redeployed (e.g., during testing), it creates fresh user accounts with **new OIDC subject IDs** even if the email addresses remain the same. This leads to duplicate accounts in MongoDB:

- Same email address (e.g., `testuser@recipes.local`)
- Different OIDC subject IDs (e.g., `3e2460a1-358c-...` vs `638e95af-93df-...`)
- Both accounts are valid and can be used to log in

## Three Solutions Implemented

### Option 1: Database Cleanup (Manual)

Run the cleanup script to find and remove duplicate accounts:

```bash
# Dry run - shows what would be deleted
./scripts/cleanup_duplicate_accounts.sh test-recipes-manager true

# Actual cleanup - removes duplicates
./scripts/cleanup_duplicate_accounts.sh test-recipes-manager false
```

This script:
1. Finds all accounts with the same email address
2. Keeps the oldest account (first in the list)
3. Deletes all other duplicates

### Option 2: Prevent Keycloak Redeploy Duplication

To prevent duplicates from occurring in the first place:

1. **Do not redeploy Keycloak unnecessarily**
   - Only redeploy when absolutely required
   - Reuse existing Keycloak deployment between test sessions

2. **Use persistent storage for Keycloak**
   - Configure Keycloak with persistent volume claims
   - This preserves user data across redeploys

3. **Clean database before Keycloak redeploy**
   ```bash
   # Before redeploying Keycloak, clean up existing accounts
   kubectl -n test-recipes-manager exec deployment/recipes-manager-database -- \
     mongosh accounts --quiet --eval "db.accounts.deleteMany({})"
   ```

### Option 3: Email-Based Deduplication (Automatic - Code Level)

The backend now implements **email-based deduplication** in the OAuth callback flow:

**Files Modified:**
- `recipes-manager/internal/features/account/repository.go` - Added `FindAccountByEmail()` method
- `recipes-manager/internal/features/account/mongo_repository.go` - Implemented email lookup with case-insensitive regex
- `recipes-manager/internal/features/account/mock_repository_test.go` - Added mock implementation
- `recipes-manager/internal/features/account/api.go` - Updated OAuth callback to check by email if OIDC identity not found
- `recipes-manager/internal/features/account/auth_callback.go` - Updated auth middleware to check by email

**How it works:**

1. When a user logs in via OAuth, the backend first tries to find the account by **OIDC issuer + subject** (the standard OIDC unique identifier)
2. If not found, it falls back to checking by **email address**
3. If an account with the same email exists (but different OIDC subject), it:
   - Logs a warning: `Email %s already exists with different OIDC identity`
   - Uses the existing account instead of creating a new one
   - Allows the user to log in successfully

**Benefits:**
- Prevents duplicate accounts from being created
- Maintains OIDC compliance (primary lookup is still by issuer+subject)
- Handles Keycloak redeploy scenarios gracefully
- No breaking changes to existing functionality

## When to Use Each Option

| Scenario | Recommended Solution |
|----------|---------------------|
| Already have duplicates in database | Option 1: Run cleanup script |
| Frequent Keycloak redeploys | Option 3: Code handles it automatically |
| Want to prevent duplicates entirely | Option 2 + Option 3 |
| Production environment | Option 3 (email-based deduplication) |

## Verification

To verify that the email-based deduplication is working:

1. Check backend logs for warnings:
   ```bash
   kubectl -n test-recipes-manager logs deployment/recipe-manager | grep "already exists with different OIDC identity"
   ```

2. Verify only one account exists per email:
   ```bash
   kubectl -n test-recipes-manager exec deployment/recipes-manager-database -- \
     mongosh accounts --quiet --eval "db.accounts.distinct('name')"
   ```

## Migration Path

If you already have duplicates:

1. **First**, deploy the updated backend with email-based deduplication (Option 3)
2. **Then**, run the cleanup script (Option 1) to remove existing duplicates
3. **Finally**, adopt best practices (Option 2) to prevent future duplicates

## Technical Details

### OIDC Subject vs Email

- **OIDC Subject (`sub`)**: The authoritative unique identifier for a user at an OIDC provider
- **Email**: A user-friendly identifier that may change or be reused

The implementation prioritizes `sub` for lookup (OIDC best practice), but falls back to email to handle the Keycloak redeploy edge case.

### Database Indexes

The MongoDB `accounts` collection has these indexes:
- `account_name`: On the `name` (email) field
- `unique_oidc_identity`: Unique compound index on `(oidcIssuer, oidcSubject)`

The unique index prevents the same OIDC identity from being created twice, but allows different identities with the same email.

### Performance Impact

The email-based fallback adds one additional database query in the worst case (when OIDC identity is not found). This is acceptable for development/testing environments.

## Related Files

- `recipes-manager/internal/features/account/api.go` - OAuth callback handler
- `recipes-manager/internal/features/account/auth_callback.go` - Authentication middleware
- `recipes-manager/internal/features/account/repository.go` - Repository interface
- `recipes-manager/internal/features/account/mongo_repository.go` - MongoDB implementation
- `scripts/cleanup_duplicate_accounts.sh` - Cleanup script
