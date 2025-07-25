#!/bin/bash

# ==============================
# AWS Security Group & NACL Usage Validator
# Author: Your Name
# Purpose: Identify usage and dependencies of SGs and NACLs in AWS
# ==============================

# Ensure required commands exist (aws, fzf, jq, column)
for cmd in aws fzf jq column; do
    if ! command -v $cmd &>/dev/null; then
        echo "Error: $cmd is required but not installed."
        exit 1
    fi
done

# =======================================
# Select AWS Profile and Region Dynamically
# =======================================
# Select AWS Profile dynamically using fzf
AWS_PROFILE=$(aws configure list-profiles | fzf --prompt="Select AWS Profile: " --height=10)
if [ -z "$AWS_PROFILE" ]; then
    echo "Error: No AWS profile selected."
    exit 1
fi

# Select AWS Region dynamically using fzf
AWS_REGION=$(aws ec2 describe-regions --query "Regions[*].RegionName" --output text | tr '\t' '\n' | fzf --prompt="Select AWS Region: " --height=10)
if [ -z "$AWS_REGION" ]; then
    echo "Error: No AWS region selected."
    exit 1
fi

# Confirmation of selected AWS Profile and Region
echo "Using AWS Profile: $AWS_PROFILE, Region: $AWS_REGION"

# Define CSV filenames with timestamp for result storage
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
SG_CSV="security_groups_${AWS_PROFILE}_${AWS_REGION}_${TIMESTAMP}.csv"
NACL_CSV="network_acls_${AWS_PROFILE}_${AWS_REGION}_${TIMESTAMP}.csv"

# =======================================
# Fetch Security Groups (SGs)
# =======================================
echo -e "\nFetching Security Groups..."
echo "GroupId,GroupName,VpcId,InUse,AttachedENIs,HasRules,ReferencedBySG,ReferencedBySGNames,Tags" > "$SG_CSV"

# Get list of all Security Group IDs in the selected region
SG_LIST=$(aws ec2 describe-security-groups --profile "$AWS_PROFILE" --region "$AWS_REGION" --query "SecurityGroups[*].GroupId" --output text)

# Loop through each Security Group to analyze
for SG_ID in $SG_LIST; do
    # Fetch details of the current Security Group
    SG_DETAILS=$(aws ec2 describe-security-groups --profile "$AWS_PROFILE" --region "$AWS_REGION" --group-ids "$SG_ID" --output json)

    # Check if SG is used in any Elastic Network Interfaces (ENIs)
    ATTACHED_ENIS=$(aws ec2 describe-network-interfaces --profile "$AWS_PROFILE" --region "$AWS_REGION" --filters "Name=group-id,Values=$SG_ID" --query "NetworkInterfaces[*].NetworkInterfaceId" --output text)

    # Check if SG has inbound or outbound rules
    HAS_RULES=$(echo "$SG_DETAILS" | jq -r '[.SecurityGroups[].IpPermissions[], .SecurityGroups[].IpPermissionsEgress[]] | length > 0')

    # Check if this SG is referenced by other Security Groups
    REFERENCED_SGS=$(aws ec2 describe-security-groups --profile "$AWS_PROFILE" --region "$AWS_REGION" \
        --query "SecurityGroups[?IpPermissions[?UserIdGroupPairs[?GroupId=='$SG_ID']] || IpPermissionsEgress[?UserIdGroupPairs[?GroupId=='$SG_ID']]].[GroupId,GroupName]" --output text)

    # Extract referenced Security Group IDs and Names
    REFERENCED_BY_SG_IDS=$(echo "$REFERENCED_SGS" | awk '{print $1}' | paste -sd "," -)
    REFERENCED_BY_SG_NAMES=$(echo "$REFERENCED_SGS" | awk '{print $2}' | paste -sd "," -)

    # Determine the usage status of the Security Group (used, referenced, or not in use)
    if [ -n "$ATTACHED_ENIS" ]; then
        IN_USE="Yes"
    elif [ -n "$REFERENCED_BY_SG_IDS" ]; then
        IN_USE="Referenced by Another SG"
    elif [ "$HAS_RULES" == "true" ]; then
        IN_USE="Not in Use (Has Rules)"
    else
        IN_USE="Not in Use (No Rules)"
        ATTACHED_ENIS="N/A"
    fi

    # Append the Security Group data to CSV file
    echo "$SG_DETAILS" | jq -r --arg IN_USE "$IN_USE" --arg ATTACHED_ENIS "$ATTACHED_ENIS" --arg REFERENCED_BY_SG_IDS "$REFERENCED_BY_SG_IDS" --arg REFERENCED_BY_SG_NAMES "$REFERENCED_BY_SG_NAMES" '
        .SecurityGroups[] |
        [
            .GroupId,
            .GroupName // "N/A",
            .VpcId,
            $IN_USE,
            $ATTACHED_ENIS,
            (if (.IpPermissions | length) > 0 or (.IpPermissionsEgress | length) > 0 then "Yes" else "No" end),
            ($REFERENCED_BY_SG_IDS // "No"),
            ($REFERENCED_BY_SG_NAMES // "No"),
            (.Tags // [] | map(.Key + "=" + .Value) | join("; "))
        ] | @csv' >> "$SG_CSV"
done

# Notify completion of Security Group validation
echo "✅ Security Groups validation completed: Results saved in $SG_CSV"

# =======================================
# Fetch Network ACLs (NACLs)
# =======================================
echo -e "\nFetching Network ACLs..."
echo "NetworkAclId,VpcId,InUse,AssociatedSubnets,HasRules,Tags" > "$NACL_CSV"

# Get list of all Network ACL IDs in the selected region
NACL_LIST=$(aws ec2 describe-network-acls --profile "$AWS_PROFILE" --region "$AWS_REGION" --query "NetworkAcls[*].NetworkAclId" --output text)

# Loop through each Network ACL to analyze
for NACL_ID in $NACL_LIST; do
    # Fetch details of the current Network ACL
    NACL_DETAILS=$(aws ec2 describe-network-acls --profile "$AWS_PROFILE" --region "$AWS_REGION" --network-acl-ids "$NACL_ID" --output json)

    # Check if NACL is associated with any subnets
    ASSOCIATED_SUBNETS=$(echo "$NACL_DETAILS" | jq -r '.NetworkAcls[].Associations[].SubnetId // empty' | paste -sd "," -)

    # Check if NACL has any rules (entries)
    HAS_RULES=$(echo "$NACL_DETAILS" | jq -r '[.NetworkAcls[].Entries[]] | length > 0')

    # Determine the usage status of the Network ACL
    if [ -n "$ASSOCIATED_SUBNETS" ]; then
        IN_USE="Yes"
    elif [ "$HAS_RULES" == "true" ]; then
        IN_USE="Not in Use (Has Rules)"
    else
        IN_USE="Not in Use (No Rules)"
        ASSOCIATED_SUBNETS="N/A"
    fi

    # Append the Network ACL data to CSV file
    echo "$NACL_DETAILS" | jq -r --arg IN_USE "$IN_USE" --arg ASSOCIATED_SUBNETS "$ASSOCIATED_SUBNETS" '
        .NetworkAcls[] |
        [
            .NetworkAclId,
            .VpcId,
            $IN_USE,
            $ASSOCIATED_SUBNETS,
            (if (.Entries | length) > 0 then "Yes" else "No" end),
            (.Tags // [] | map(.Key + "=" + .Value) | join("; "))
        ] | @csv' >> "$NACL_CSV"
done

# Notify completion of Network ACL validation
echo "✅ Network ACL validation completed: Results saved in $NACL_CSV"

