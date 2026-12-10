#!/usr/bin/env bash

set -euo pipefail

CPU_THRESHOLD=90
MEM_THRESHOLD=85
DISK_THRESHOLD=80
JSON_OUTPUT=false

LOG_FILE="health_log.txt"
MAX_LOG_SIZE=$((5 * 1024 * 1024))

EXIT_CODE=0

usage() {
  cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --cpu N       CPU warning threshold percentage (default: 90)
  --mem N       Memory warning threshold percentage (default: 85)
  --disk N      Disk warning threshold percentage (default: 80)
  --json        Output result as JSON
  --help        Show this help message

Exit codes:
  0 = healthy
  1 = warning
  2 = critical
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --cpu)
      CPU_THRESHOLD="$2"
      shift 2
      ;;
    --mem)
      MEM_THRESHOLD="$2"
      shift 2
      ;;
    --disk)
      DISK_THRESHOLD="$2"
      shift 2
      ;;
    --json)
      JSON_OUTPUT=true
      shift
      ;;
    --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 2
      ;;
  esac
done

rotate_log() {
  if [[ -f "$LOG_FILE" ]]; then
    local log_size
    log_size=$(stat -c%s "$LOG_FILE")

    if (( log_size >= MAX_LOG_SIZE )); then
      mv "$LOG_FILE" "${LOG_FILE}.1"
      : > "$LOG_FILE"
    fi
  fi
}

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

CPU_USAGE=$(awk '
  BEGIN {
    getline < "/proc/stat"
    user=$2
    nice=$3
    sys=$4
    idle=$5
    iowait=$6
    irq=$7
    softirq=$8
    steal=$9

    total=user+nice+sys+idle+iowait+irq+softirq+steal
    busy=total-idle-iowait

    if (total > 0) {
      printf "%.2f", (busy/total)*100
    } else {
      printf "0.00"
    }
  }
')

MEM_USAGE=$(free | awk '
  /Mem:/ {
    if ($2 > 0) {
      printf "%.2f", (($2-$7)/$2)*100
    } else {
      printf "0.00"
    }
  }
')

LOAD_AVERAGE=$(awk '{print $1" "$2" "$3}' /proc/loadavg)

TOP_PROCESSES=$(ps -eo pid,comm,%mem --sort=-%mem | head -n 6)

DISK_INFO=$(df -P -x tmpfs -x devtmpfs | awk 'NR > 1 {
  gsub("%", "", $5)
  printf "%s:%s:%s\n", $6, $5, $2
}')

WARNINGS=()

CPU_INT=${CPU_USAGE%.*}
MEM_INT=${MEM_USAGE%.*}

if (( CPU_INT >= CPU_THRESHOLD )); then
  WARNINGS+=("CPU usage ${CPU_USAGE}% exceeds threshold ${CPU_THRESHOLD}%")
fi

if (( MEM_INT >= MEM_THRESHOLD )); then
  WARNINGS+=("Memory usage ${MEM_USAGE}% exceeds threshold ${MEM_THRESHOLD}%")
fi

while IFS=: read -r mount usage _; do
  if [[ -z "$mount" ]]; then
    continue
  fi

  if (( usage >= DISK_THRESHOLD )); then
    WARNINGS+=("Disk usage on ${mount} is ${usage}% (threshold ${DISK_THRESHOLD}%)")
  fi

  if (( usage >= 95 )); then
    EXIT_CODE=2
  fi
done <<< "$DISK_INFO"

if (( CPU_INT >= 95 || MEM_INT >= 95 )); then
  EXIT_CODE=2
elif (( ${#WARNINGS[@]} > 0 && EXIT_CODE < 2 )); then
  EXIT_CODE=1
fi

rotate_log

if [[ "$JSON_OUTPUT" == true ]]; then

  WARNINGS_JSON="[]"

  if (( ${#WARNINGS[@]} > 0 )); then
    WARNINGS_JSON=$(printf '%s\n' "${WARNINGS[@]}" |
      python3 -c '
import json
import sys
print(json.dumps([line.rstrip("\n") for line in sys.stdin]))
')
  fi

  DISKS_JSON=$(printf '%s\n' "$DISK_INFO" |
    python3 -c '
import json
import sys

items = []

for line in sys.stdin:
    line = line.strip()

    if not line:
        continue

    mount, usage, size = line.split(":", 2)

    items.append({
        "mount": mount,
        "usage_percent": int(usage),
        "size_kb": int(size)
    })

print(json.dumps(items))
')

  JSON_RESULT=$(cat <<EOF
{
  "timestamp": "$TIMESTAMP",
  "status": "$(case "$EXIT_CODE" in 0) echo healthy ;; 1) echo warning ;; *) echo critical ;; esac)",
  "cpu_percent": $CPU_USAGE,
  "memory_percent": $MEM_USAGE,
  "load_average": "$LOAD_AVERAGE",
  "disks": $DISKS_JSON,
  "warnings": $WARNINGS_JSON
}
EOF
)

  echo "$JSON_RESULT"
  echo "$JSON_RESULT" >> "$LOG_FILE"

else

  {
    echo "========================================"
    echo "Timestamp: $TIMESTAMP"
    echo "CPU Usage: ${CPU_USAGE}%"
    echo "Memory Usage: ${MEM_USAGE}%"
    echo "Load Average: $LOAD_AVERAGE"
    echo
    echo "Disk Usage:"
    df -h -x tmpfs -x devtmpfs
    echo
    echo "Top 5 Processes by Memory:"
    echo "$TOP_PROCESSES"

    if (( ${#WARNINGS[@]} > 0 )); then
      echo
      for warning in "${WARNINGS[@]}"; do
        echo "[WARNING] $warning"
      done
    fi

    echo
  } | tee -a "$LOG_FILE"

fi

exit "$EXIT_CODE"
