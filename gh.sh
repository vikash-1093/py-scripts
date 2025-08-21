#!/bin/bash

# Personal Access Token with repo scope (DO NOT hardcode in production)
TOKEN="${GITHUB_TOKEN}"

# Source GitHub username
SOURCE_USER="vikash-one"

# Target GitHub account (user or organization)
DEST_USER="vikash-694"

# List of repositories to transfer
REPOS=(
    "scripts"
    "pmm-docker-prod"
    "pmm-docker-compose"
    "pmm-docker-setup"
    "daily-use-scripts"
    "cloud-automation-scripts"
    "office-scripts"
    "cross-account-migration-for-amazon-dynamodb"
    "pa-services"
    "backup-scripts"
    "github-actions-test"
    "Desktop"
    "py-scripts"
    "pmm-docker-based-on-prod"
)

# Loop and transfer each repo
for REPO in "${REPOS[@]}"; do
  echo "🔄 Transferring $REPO..."
  
  RESPONSE=$(curl -s -w "%{http_code}" -o response.json -X POST \
    -H "Authorization: token $TOKEN" \
    -H "Accept: application/vnd.github+json" \
    -H "Content-Type: application/json" \
    -d "{\"new_owner\":\"$DEST_USER\"}" \
    "https://api.github.com/repos/$SOURCE_USER/$REPO/transfer")
  
  if [[ "$RESPONSE" == "202" || "$RESPONSE" == "201" || "$RESPONSE" == "200" ]]; then
    echo "✅ $REPO transfer initiated successfully."
  else
    echo "❌ Failed to transfer $REPO. Status code: $RESPONSE"
    cat response.json
  fi
  
  echo ""
done

# Clean up
rm -f response.json

