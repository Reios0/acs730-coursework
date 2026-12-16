#!/usr/bin/env bash
# usage: wait-ssm.sh <count>   block until that many final-project instances are Online in SSM
set -euo pipefail
want=${1:-1}
until [ "$(aws ssm describe-instance-information \
    --filters Key=tag:Project,Values=final-project \
    --query 'length(InstanceInformationList[?PingStatus==`Online`])' --output text)" = "$want" ]; do
  echo 'waiting for SSM agent registration'; sleep 10
done
echo "$want instance(s) online"

