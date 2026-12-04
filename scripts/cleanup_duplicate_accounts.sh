#!/usr/bin/env bash
# Script to clean up duplicate accounts from MongoDB
# This addresses the issue where Keycloak redeploys create new user identities
# with the same email but different OIDC subject IDs

set -e

NAMESPACE="${1:-test-recipes-manager}"
DRY_RUN="${2:-false}"

echo "=== Duplicate Account Cleanup ==="
echo "Namespace: $NAMESPACE"
echo "Dry Run: $DRY_RUN"
echo ""

# Function to execute MongoDB command
mongo_exec() {
    local command="$1"
    kubectl -n "$NAMESPACE" exec deployment/recipes-manager-database -- mongosh accounts --quiet --eval "$command" 2>/dev/null
}

# Function to find duplicate accounts by email
echo "Searching for duplicate accounts (same email, different OIDC subjects)..."
echo ""

# Get all accounts grouped by email
DUPLICATES=$(mongo_exec "
    db.accounts.aggregate([
        {
            \$group: {
                _id: \$name,
                count: { \$sum: 1 },
                subjects: { \$addToSet: \$oidcSubject },
                ids: { \$addToSet: \"\$_id\" }
            }
        },
        { \$match: { count: { \$gt: 1 } } }
    ])
")

if [ -z "$DUPLICATES" ] || [ "$DUPLICATES" = "null" ] || [ "$DUPLICATES" = "[]" ]; then
    echo "✅ No duplicate accounts found!"
    exit 0
fi

echo "Found duplicate accounts:"
echo "$DUPLICATES"
echo ""

# Parse the duplicates and process them
echo "Processing duplicates..."
echo ""

# Extract the JSON array and process each duplicate group
echo "$DUPLICATES" | grep -o '"_id":"[^"]*"' | while read -r line; do
    EMAIL=$(echo "$line" | sed 's/"_id":"\([^"]*\)"/\1/')
    echo "🔍 Found duplicates for email: $EMAIL"
    
    # Get all accounts with this email
    ACCOUNTS=$(mongo_exec "db.accounts.find({name: '$EMAIL'}).toArray()")
    echo "   Accounts:"
    echo "$ACCOUNTS" | grep -E '(_id|oidcSubject|oidcIssuer)' | head -20
    
    # Keep the first one (oldest) and delete the rest
    # Get all _id values
    IDS=$(echo "$ACCOUNTS" | grep -o '"_id":"[^"]*"' | sed 's/"_id":"\([^"]*\)"/\1/')
    
    # Convert to array
    ID_ARRAY=($IDS)
    
    if [ ${#ID_ARRAY[@]} -gt 1 ]; then
        # Keep the first ID, delete the rest
        FIRST_ID="${ID_ARRAY[0]}"
        echo "   ✅ Keeping: $FIRST_ID"
        
        # Build list of IDs to delete (all except first)
        TO_DELETE=("${ID_ARRAY[@]:1}")
        for DELETE_ID in "${TO_DELETE[@]}"; do
            echo "   🗑️  Would delete: $DELETE_ID"
            if [ "$DRY_RUN" = "false" ]; then
                echo "   Deleting $DELETE_ID..."
                mongo_exec "db.accounts.deleteOne({_id: ObjectId('$DELETE_ID')})"
                echo "   ✅ Deleted $DELETE_ID"
            else
                echo "   (Dry run - not actually deleting)"
            fi
        done
    fi
    echo ""
done

echo "=== Cleanup Complete ==="
if [ "$DRY_RUN" = "true" ]; then
    echo "NOTE: This was a dry run. No changes were made."
    echo "To actually clean up, run: $0 $NAMESPACE false"
fi
