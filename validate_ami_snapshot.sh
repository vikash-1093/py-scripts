#!/bin/bash

# Validate AWS AMIs and Snapshots Usage
# Author: Your Name

# Select AWS Profile and Region Dynamically
AWS_PROFILE=$(aws configure list-profiles | fzf --prompt="Select AWS Profile: " --height=10)
AWS_REGION=$(aws ec2 describe-regions --query "Regions[*].RegionName" --output text | tr '\t' '\n' | fzf --prompt="Select AWS Region: " --height=10)

# Confirm selections
echo "Using AWS Profile: $AWS_PROFILE, Region: $AWS_REGION"

# Define CSV filenames
AMI_CSV="amis_${AWS_PROFILE}_${AWS_REGION}_$(date +"%Y%m%d_%H%M%S").csv"
SNAPSHOT_CSV="snapshots_${AWS_PROFILE}_${AWS_REGION}_$(date +"%Y%m%d_%H%M%S").csv"

# =======================================
# Fetch AMIs
# =======================================
echo "Fetching AMIs..."
echo "ImageId,Name,State,InUse,AssociatedInstances,Tags" > "$AMI_CSV"
AMI_LIST=$(aws ec2 describe-images --profile "$AWS_PROFILE" --region "$AWS_REGION" --owners self --query "Images[*].ImageId" --output text)

for AMI_ID in $AMI_LIST; do
    AMI_DETAILS=$(aws ec2 describe-images --profile "$AWS_PROFILE" --region "$AWS_REGION" --image-ids "$AMI_ID" --output json)
    ASSOCIATED_INSTANCES=$(aws ec2 describe-instances --profile "$AWS_PROFILE" --region "$AWS_REGION" --filters "Name=image-id,Values=$AMI_ID" --query "Reservations[*].Instances[*].InstanceId" --output text)
    if [ -n "$ASSOCIATED_INSTANCES" ]; then
        IN_USE="Yes"
    else
        IN_USE="No"
    fi

    # Output AMI details to CSV
    echo "$AMI_DETAILS" | jq -r --arg IN_USE "$IN_USE" --arg ASSOCIATED_INSTANCES "$ASSOCIATED_INSTANCES" '
        .Images[] |
        [
            .ImageId,
            .Name,
            .State,
            $IN_USE,
            $ASSOCIATED_INSTANCES,
            (.Tags // [] | map(.Key + "=" + .Value) | join("; "))
        ] | @csv' >> "$AMI_CSV"
done
echo "✅ AMI validation completed: Results saved in $AMI_CSV"

# =======================================
# Fetch Snapshots
# =======================================
echo "Fetching Snapshots..."
echo "SnapshotId,VolumeId,State,InUse,AssociatedVolumes,Tags" > "$SNAPSHOT_CSV"
SNAPSHOT_LIST=$(aws ec2 describe-snapshots --profile "$AWS_PROFILE" --region "$AWS_REGION" --owner-ids self --query "Snapshots[*].SnapshotId" --output text)

for SNAPSHOT_ID in $SNAPSHOT_LIST; do
    SNAPSHOT_DETAILS=$(aws ec2 describe-snapshots --profile "$AWS_PROFILE" --region "$AWS_REGION" --snapshot-ids "$SNAPSHOT_ID" --output json)
    ASSOCIATED_VOLUMES=$(aws ec2 describe-volumes --profile "$AWS_PROFILE" --region "$AWS_REGION" --filters "Name=snapshot-id,Values=$SNAPSHOT_ID" --query "Volumes[*].VolumeId" --output text)
    if [ -n "$ASSOCIATED_VOLUMES" ]; then
        IN_USE="Yes"
    else
        IN_USE="No"
    fi

    # Output Snapshot details to CSV
    echo "$SNAPSHOT_DETAILS" | jq -r --arg IN_USE "$IN_USE" --arg ASSOCIATED_VOLUMES "$ASSOCIATED_VOLUMES" '
        .Snapshots[] |
        [
            .SnapshotId,
            .VolumeId,
            .State,
            $IN_USE,
            $ASSOCIATED_VOLUMES,
            (.Tags // [] | map(.Key + "=" + .Value) | join("; "))
        ] | @csv' >> "$SNAPSHOT_CSV"
done
echo "✅ Snapshot validation completed: Results saved in $SNAPSHOT_CSV"

