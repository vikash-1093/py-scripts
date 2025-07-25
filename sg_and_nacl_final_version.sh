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
AWS_PROFILE=$(aws configure list-profiles | fzf --prompt="Select AWS Profile: " --height=10)
if [ -z "$AWS_PROFILE" ]; then
    echo "Error: No AWS profile selected."
    exit 1
fi

AWS_REGION=$(aws ec2 describe-regions --query "Regions[*].RegionName" --output text | tr '\t' '\n' | fzf --prompt="Select AWS Region: " --height=10)
if [ -z "$AWS_REGION" ]; then
    echo "Error: No AWS region selected."
    exit 1
fi

# Confirmation
echo "Using AWS Profile: $AWS_PROFILE, Region: $AWS_REGION"

# =======================================
# Choose Resource Type to Fetch
# =======================================
CHOICE=$(echo -e "Security Groups\nNetwork ACLs\nBoth" | fzf --prompt="Choose resources to fetch: ")
case "$CHOICE" in
    "Security Groups") FETCH_SG=true ;;
    "Network ACLs") FETCH_NACL=true ;;
    "Both") FETCH_SG=true; FETCH_NACL=true ;;
    *) echo "No valid choice selected. Exiting."; exit 1 ;;
esac

# Define CSV filenames
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
SG_CSV="security_groups_${AWS_PROFILE}_${AWS_REGION}_${TIMESTAMP}.csv"
NACL_CSV="network_acls_${AWS_PROFILE}_${AWS_REGION}_${TIMESTAMP}.csv"

# =======================================
# Fetch Security Groups (SGs)
# =======================================
if [ "$FETCH_SG" = true ]; then
    echo -e "\nFetching Security Groups..."
    if [ ! -f "$SG_CSV" ]; then
        echo "GroupId,GroupName,VpcId,InUse,AttachedENIs,HasRules,ReferencedBySG,ReferencedBySGNames,Tags" > "$SG_CSV"
    fi

    SG_LIST=$(aws ec2 describe-security-groups --profile "$AWS_PROFILE" --region "$AWS_REGION" --query "SecurityGroups[*].GroupId" --output text)

    for SG_ID in $SG_LIST; do
        SG_DETAILS=$(aws ec2 describe-security-groups --profile "$AWS_PROFILE" --region "$AWS_REGION" --group-ids "$SG_ID" --output json)

        ATTACHED_ENIS=$(aws ec2 describe-network-interfaces --profile "$AWS_PROFILE" --region "$AWS_REGION" --filters "Name=group-id,Values=$SG_ID" --query "NetworkInterfaces[*].NetworkInterfaceId" --output text)

        HAS_RULES=$(echo "$SG_DETAILS" | jq -r '[.SecurityGroups[].IpPermissions[], .SecurityGroups[].IpPermissionsEgress[]] | any')

        REFERENCED_SGS=$(aws ec2 describe-security-groups --profile "$AWS_PROFILE" --region "$AWS_REGION" \
            --query "SecurityGroups[?IpPermissions[?UserIdGroupPairs[?GroupId=='$SG_ID']] || IpPermissionsEgress[?UserIdGroupPairs[?GroupId=='$SG_ID']]].[GroupId,GroupName]" --output text)

        REFERENCED_BY_SG_IDS=$(echo "$REFERENCED_SGS" | awk '{print $1}' | paste -sd "," -)
        REFERENCED_BY_SG_NAMES=$(echo "$REFERENCED_SGS" | awk '{print $2}' | paste -sd "," -)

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

    echo "✅ Security Groups validation completed: Results saved in $SG_CSV"
fi

# =======================================
# Fetch Network ACLs (NACLs)
# =======================================
if [ "$FETCH_NACL" = true ]; then
    echo -e "\nFetching Network ACLs..."
    if [ ! -f "$NACL_CSV" ]; then
        echo "NetworkAclId,VpcId,InUse,AssociatedSubnets,HasRules,Tags" > "$NACL_CSV"
    fi

    NACL_LIST=$(aws ec2 describe-network-acls --profile "$AWS_PROFILE" --region "$AWS_REGION" --query "NetworkAcls[*].NetworkAclId" --output text)

    for NACL_ID in $NACL_LIST; do
        NACL_DETAILS=$(aws ec2 describe-network-acls --profile "$AWS_PROFILE" --region "$AWS_REGION" --network-acl-ids "$NACL_ID" --output json)

        ASSOCIATED_SUBNETS=$(echo "$NACL_DETAILS" | jq -r '.NetworkAcls[].Associations[].SubnetId // empty' | paste -sd "," -)

        HAS_RULES=$(echo "$NACL_DETAILS" | jq -r '[.NetworkAcls[].Entries[]] | any')

        if [ -n "$ASSOCIATED_SUBNETS" ]; then
            IN_USE="Yes"
        elif [ "$HAS_RULES" == "true" ]; then
            IN_USE="Not in Use (Has Rules)"
        else
            IN_USE="Not in Use (No Rules)"
            ASSOCIATED_SUBNETS="N/A"
        fi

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

    echo "✅ Network ACL validation completed: Results saved in $NACL_CSV"
fi
