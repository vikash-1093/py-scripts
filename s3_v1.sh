#!/bin/bash

# Variables (update as needed)
PROFILE="wallet"
REGION="ap-south-1"
BUCKET="mob-prod"
PREFIX="paymentsmobservices/"

echo "Bucket: s3://$BUCKET/$PREFIX"
echo "Using profile: $PROFILE | region: $REGION"
echo "------------------------------------------------"

# Get raw values (objects count + total size in bytes)
read OBJECTS SIZE <<< $(aws s3api list-objects-v2 \
  --bucket "$BUCKET" \
  --prefix "$PREFIX" \
  --profile "$PROFILE" \
  --region "$REGION" \
  --query '[length(Contents[]), sum(Contents[].Size)]' \
  --output text)

# Convert bytes to GB and TB
GB=$((SIZE / 1024 / 1024 / 1024))
TB=$((SIZE / 1024 / 1024 / 1024 / 1024))

echo "Total Objects : $OBJECTS"
echo "Total Size    : $SIZE bytes (~${GB} GB / ${TB} TB)"
echo

# Per storage class breakdown
echo "Objects by Storage Class:"
aws s3api list-objects-v2 \
  --bucket "$BUCKET" \
  --prefix "$PREFIX" \
  --profile "$PROFILE" \
  --region "$REGION" \
  --query 'Contents[].{Key: Key, Size: Size, StorageClass: StorageClass}' \
  --output text | \
  awk '{count[$3]++; size[$3]+=$2} 
       END {for (c in count) printf "%-15s %10d objects %15d bytes (~%d GB)\n", c, count[c], size[c], size[c]/1024/1024/1024}'
