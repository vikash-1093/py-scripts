#!/bin/bash

# Colors
GREEN="\033[0;32m"
RED="\033[0;31m"
YELLOW="\033[1;33m"
NC="\033[0m" # No Color

# Icons
SUCCESS="✅"
FAILURE="❌"
WARNING="⚠️"

echo -e "\n🔍 Checking OpsPanel Health Endpoints...\n"

# Define endpoints with names
declare -A endpoints=(
  ["https://opspanel-stg.fcpainternal.in/opspanel/health"]="v1"
  ["https://opspanel-stg.fcpainternal.in/health"]="v2"
  ["https://opspanel.fcpainternal.in/opspanel/health"]="v1"
  ["https://opspanel.fcpainternal.in/health"]="v2"
  ["https://opspanel-qa.fcpainternal.in/health"]="v1"
  ["https://opspanel-qa.fcpainternal.in/opspanel/health"]="v2"
)

overall_status=0

for url in "${!endpoints[@]}"; do
  version=${endpoints[$url]}
  
  # Make HTTP request
  response=$(curl -s -o /dev/null -w "%{http_code}" "$url")

  # Evaluate response
  if [[ $response -eq 200 ]]; then
    icon=$SUCCESS
    color=$GREEN
  elif [[ $response -ge 400 && $response -lt 500 ]]; then
    icon=$WARNING
    color=$YELLOW
    overall_status=1
  else
    icon=$FAILURE
    color=$RED
    overall_status=1
  fi

  printf "📍 %-55s (%s)   ${color}%s %s${NC}\n" "$url" "$version" "$icon" "$response"
done

# Final summary
if [[ $overall_status -eq 0 ]]; then
  echo -e "\n🟢 ${GREEN}All systems nominal.${NC}"
else
  echo -e "\n🔴 ${RED}Some endpoints are failing. Please check logs.${NC}"
fi

