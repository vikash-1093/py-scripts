#!/bin/bash

# Colors
GREEN="\033[0;32m"
RED="\033[0;31m"
YELLOW="\033[1;33m"
CYAN="\033[0;36m"
BOLD="\033[1m"
NC="\033[0m" # No Color

# Icons
SUCCESS="✅"
FAILURE="❌"
WARNING="⚠️"
INFO="🔍"

# Title
echo -e "\n${BOLD}${INFO} Deep Health Check for OpsPanel Endpoints${NC}"
echo "-----------------------------------------------------------"

# Define endpoints with labels
declare -A endpoints=(
  ["https://opspanel-stg.fcpainternal.in/opspanel/health"]="STG v1"
  ["https://opspanel-stg.fcpainternal.in/health"]="STG v2"
  ["https://opspanel.fcpainternal.in/opspanel/health"]="PROD v1"
  ["https://opspanel.fcpainternal.in/health"]="PROD v2"
  ["https://opspanel-qa.fcpainternal.in/health"]="QA v1"
  ["https://opspanel-qa.fcpainternal.in/opspanel/health"]="QA v2"
)

# Initialize summary counters
ok_count=0
warn_count=0
fail_count=0

# Loop through each endpoint
for url in "${!endpoints[@]}"; do
  label="${endpoints[$url]}"
  
  # Measure HTTP status, latency, and check content
  result=$(curl -s -w "%{http_code} %{time_total}" -o /tmp/opspanel_health_out "$url")
  status=$(echo "$result" | awk '{print $1}')
  latency=$(echo "$result" | awk '{print $2}')
  content=$(cat /tmp/opspanel_health_out | tr -d '\n')

  # Determine status type
  if [[ "$status" == "200" && "$content" =~ [Hh]ealthy ]]; then
    icon=$SUCCESS
    color=$GREEN
    status_msg="Healthy"
    ((ok_count++))
  elif [[ "$status" == "200" ]]; then
    icon=$WARNING
    color=$YELLOW
    status_msg="No 'Healthy' in response"
    ((warn_count++))
  else
    icon=$FAILURE
    color=$RED
    status_msg="HTTP $status"
    ((fail_count++))
  fi

  # Output formatted line
  printf "%s %-55s %-8s ${color}%s %-30s${NC} 🕒 %0.2fs\n" \
    "$icon" "$label" "" "$status_msg" "($url)" "$latency"
done

# Summary
echo -e "\n📊 ${BOLD}Summary:${NC}"
echo -e "${GREEN}$SUCCESS Healthy: $ok_count${NC}"
echo -e "${YELLOW}$WARNING Warning: $warn_count${NC}"
echo -e "${RED}$FAILURE Critical: $fail_count${NC}"

# Final result
if [[ $fail_count -eq 0 && $warn_count -eq 0 ]]; then
  echo -e "\n🟢 ${GREEN}${BOLD}All endpoints are healthy and responsive.${NC}"
elif [[ $fail_count -eq 0 ]]; then
  echo -e "\n🟡 ${YELLOW}${BOLD}Some endpoints responded but with incomplete health indicators.${NC}"
else
  echo -e "\n🔴 ${RED}${BOLD}One or more endpoints are failing. Please investigate urgently.${NC}"
fi

# Cleanup
rm -f /tmp/opspanel_health_out

