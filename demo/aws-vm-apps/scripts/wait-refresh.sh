#!/usr/bin/env bash
# terraform apply 는 instance refresh 완료를 기다리지 않는다.
# 배포 완료 여부를 CI 에서 확인할 때 사용.
#   ./scripts/wait-refresh.sh <asg-name> [timeout-seconds]
set -euo pipefail

ASG="${1:?usage: $0 <asg-name> [timeout-seconds]}"
TIMEOUT="${2:-1800}"
INTERVAL=20
elapsed=0

while (( elapsed < TIMEOUT )); do
  read -r STATUS PCT <<<"$(aws autoscaling describe-instance-refreshes \
    --auto-scaling-group-name "$ASG" --max-records 1 \
    --query 'InstanceRefreshes[0].[Status,PercentageComplete]' --output text)"

  echo "$(date +%T) ${ASG}: ${STATUS} (${PCT}%)"

  case "$STATUS" in
    Successful)                                   exit 0 ;;
    None|"")                                      echo "진행 중인 instance refresh 가 없습니다."; exit 0 ;;
    Failed|Cancelled|RollbackSuccessful|RollbackFailed) exit 1 ;;
  esac

  sleep "$INTERVAL"
  elapsed=$(( elapsed + INTERVAL ))
done

echo "timeout (${TIMEOUT}s)" >&2
exit 1
