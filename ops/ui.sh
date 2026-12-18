#!/bin/bash
# Open a monitoring UI on this laptop through SSM (the UIs have ClusterIP Services only;
# no port is opened on the node or in the security group).
#
# usage: ops/ui.sh [grafana|prometheus|alertmanager]   (default: grafana)
#   grafana      -> http://localhost:3000  (user admin, password in SSM /dv-mergen-tlegen-7343/grafana/admin-password)
#   prometheus   -> http://localhost:9090
#   alertmanager -> http://localhost:9093
# Runs in the foreground; Ctrl+C closes the tunnel.
# exit: 0 closed | 1 service not found | 2 usage | 3 missing tool / AWS access
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$SELF")"
# shellcheck source=ops/lib.sh
. ./lib.sh

usage() { sed -n '2,10p' "$SELF" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -le 1 ] || usage
case "${1:-grafana}" in
  grafana)      svc=$PREFIX-monitoring-grafana;     port=80;   local_port=3000 ;;
  prometheus)   svc=$PREFIX-kps-prometheus;          port=9090; local_port=9090 ;;
  alertmanager) svc=$PREFIX-kps-alertmanager;        port=9093; local_port=9093 ;;
  -h|--help|*)  usage ;;
esac
need session-manager-plugin
need_aws

# ClusterIP of the Service, read on the node (kubectl runs there, not here)
ip=$(node_run 60 "kubectl -n $PREFIX-monitoring get svc $svc -o jsonpath='{.spec.clusterIP}'" \
  | grep -Eo '^10\.[0-9]+\.[0-9]+\.[0-9]+$' | head -1) || true
[ -n "$ip" ] || fail "service $svc not found"

log "$1 ($svc $ip:$port) -> http://localhost:$local_port   (Ctrl+C to stop)"
[ "${1:-grafana}" = grafana ] && log "login: admin / password: aws ssm get-parameter --name /$PREFIX/grafana/admin-password --with-decryption --query Parameter.Value --output text"
exec aws ssm start-session --target "$NODE_INSTANCE_ID" --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "host=$ip,portNumber=$port,localPortNumber=$local_port"
