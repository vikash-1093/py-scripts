#!/bin/bash

# ==============================
# AWS AMIs & Snapshots Validator
# Author: Your Name
# Purpose: Identify usage and dependencies of AMIs and EBS Snapshots in AWS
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
CHOICE=$(echo -e "AMIs\nSnapshots\nBoth" | fzf --prompt="Choose resources to fetch: ")
case "$CHOICE" in
    "AMIs") FETCH_AMI=true ;;
    "Snapshots") FETCH_SNAPSHOT=true ;;
    "Both") FETCH_AMI=true; FETCH_SNAPSHOT=true ;;
    *) echo "No valid choice selected. Exiting."; exit 1 ;;
esac

# Define CSV filenames
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
AMI_CSV="amis_${AWS_PROFILE}_${AWS_REGION}_${TIMESTAMP}.csv"
SNAPSHOT_CSV="snapshots_${AWS_PROFILE}_${AWS_REGION}_${TIMESTAMP}.csv"

# =======================================
# Fetch Amazon Machine Images (AMIs)
# =======================================
if [ "$FETCH_AMI" = true ]; then
    echo -e "\nFetching AMIs..."
    if [ ! -f "$AMI_CSV" ]; then
        echo "ImageId,Name,State,CreationDate,RootDeviceType,Platform,VirtualizationType,OwnerId,SnapshotId,InUse,Tags" > "$AMI_CSV"
    fi

    AMI_LIST=$(aws ec2 describe-images --owners self --profile "$AWS_PROFILE" --region "$AWS_REGION" --query "Images[*].ImageId" --output text)

    for AMI_ID in $AMI_LIST; do
        AMI_DETAILS=$(aws ec2 describe-images --owners self --profile "$AWS_PROFILE" --region "$AWS_REGION" --image-ids "$AMI_ID" --output json)

        ROOT_DEVICE_TYPE=$(echo "$AMI_DETAILS" | jq -r '.Images[].RootDeviceType')
        PLATFORM=$(echo "$AMI_DETAILS" | jq -r '.Images[].Platform // "Unknown"')
        VIRTUALIZATION_TYPE=$(echo "$AMI_DETAILS" | jq -r '.Images[].VirtualizationType')
        OWNER_ID=$(echo "$AMI_DETAILS" | jq -r '.Images[].OwnerId')
        SNAPSHOT_ID=$(echo "$AMI_DETAILS" | jq -r '.Images[].BlockDeviceMappings[].Ebs.SnapshotId // empty')
        CREATION_DATE=$(echo "$AMI_DETAILS" | jq -r '.Images[].CreationDate')
        STATE=$(echo "$AMI_DETAILS" | jq -r '.Images[].State')

        # Check if AMI is in use (used by instances)
        IN_USE=$(aws ec2 describe-instances --profile "$AWS_PROFILE" --region "$AWS_REGION" --filters "Name=image-id,Values=$AMI_ID" --query "Reservations[*].Instances[*].InstanceId" --output text)

        if [ -z "$IN_USE" ]; then
            IN_USE="No"
        else
            IN_USE="Yes"
        fi

        TAGS=$(echo "$AMI_DETAILS" | jq -r '.Images[].Tags // [] | map(.Key + "=" + .Value) | join("; ")')

        echo "$AMI_ID,$(echo "$AMI_DETAILS" | jq -r '.Images[].Name // "N/A"'),$STATE,$CREATION_DATE,$ROOT_DEVICE_TYPE,$PLATFORM,$VIRTUALIZATION_TYPE,$OWNER_ID,$SNAPSHOT_ID,$IN_USE,$TAGS" >> "$AMI_CSV"
    done

    echo "✅ AMIs validation completed: Results saved in $AMI_CSV"
fi

# =======================================
# Fetch EBS Snapshots
# =======================================
if [ "$FETCH_SNAPSHOT" = true ]; then
    echo -e "\nFetching Snapshots..."
    if [ ! -f "$SNAPSHOT_CSV" ]; then
        echo "SnapshotId,VolumeId,State,StartTime,Size,Encrypted,AMIUsage,Tags" > "$SNAPSHOT_CSV"
    fi

    SNAPSHOT_LIST=$(aws ec2 describe-snapshots --owner-id self --profile "$AWS_PROFILE" --region "$AWS_REGION" --query "Snapshots[*].SnapshotId" --output text)

    for SNAPSHOT_ID in $SNAPSHOT_LIST; do
        SNAPSHOT_DETAILS=$(aws ec2 describe-snapshots --profile "$AWS_PROFILE" --region "$AWS_REGION" --snapshot-ids "$SNAPSHOT_ID" --output json)

        VOLUME_ID=$(echo "$SNAPSHOT_DETAILS" | jq -r '.Snapshots[].VolumeId')
        STATE=$(echo "$SNAPSHOT_DETAILS" | jq -r '.Snapshots[].State')
        SIZE=$(echo "$SNAPSHOT_DETAILS" | jq -r '.Snapshots[].VolumeSize')
        ENCRYPTED=$(echo "$SNAPSHOT_DETAILS" | jq -r '.Snapshots[].Encrypted')
        START_TIME=$(echo "$SNAPSHOT_DETAILS" | jq -r '.Snapshots[].StartTime')

        # Check if snapshot is used in an AMI
        AMI_USAGE=$(aws ec2 describe-images --profile "$AWS_PROFILE" --region "$AWS_REGION" --filters "Name=block-device-mapping.snapshot-id,Values=$SNAPSHOT_ID" --query "Images[*].ImageId" --output text)

        if [ -z "$AMI_USAGE" ]; then
            AMI_USAGE="No"
        else
            AMI_USAGE="Yes"
        fi

        TAGS=$(echo "$SNAPSHOT_DETAILS" | jq -r '.Snapshots[].Tags // [] | map(.Key + "=" + .Value) | join("; ")')

        echo "$SNAPSHOT_ID,$VOLUME_ID,$STATE,$START_TIME,$SIZE,$ENCRYPTED,$AMI_USAGE,$TAGS" >> "$SNAPSHOT_CSV"
    done

    echo "✅ Snapshots validation completed: Results saved in $SNAPSHOT_CSV"
fi
