#!/bin/bash

# Variables (update as needed)
PROFILE="wallet"    # AWS CLI profile name
REGION="ap-south-1"          # Region of bucket
BUCKET="mob-prod"
PREFIX="paymentsmobservices/"

echo "Calculating S3 bucket statistics for s3://$BUCKET/$PREFIX"
echo "Using profile: $PROFILE | region: $REGION"
echo "---------------------------------------------"

# Total objects & size
aws s3api list-objects-v2 \
  --bucket "$BUCKET" \
  --prefix "$PREFIX" \
  --profile "$PROFILE" \
  --region "$REGION" \
  --query '[length(Contents[]), sum(Contents[].Size)]' \
  --output text

# Breakdown by storage class
echo -e "\nObject counts by Storage Class:"
aws s3api list-objects-v2 \
  --bucket "$BUCKET" \
  --prefix "$PREFIX" \
  --profile "$PROFILE" \
  --region "$REGION" \
  --query 'Contents[].StorageClass' \
  --output text | tr '\t' '\n' | sort | uniq -c

#Bash Script – Bucket Size & Object Count by Storage Class
