#!/usr/bin/env bash
#
# mint-deployer-kubeconfig.sh -- build ~/.kube/final-deployer.conf, a
# kubeconfig that authenticates as the "deployer" ServiceAccount in the
# "final" namespace instead of as the kind cluster admin. The token lasts
# 24 hours, so run this again at the start of every session.

set -euo pipefail

CONF="$HOME/.kube/final-deployer.conf"
CTX="kind-acs730-final"
NS="final"
SA="deployer"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

kubectl config use-context "$CTX" >/dev/null
kubectl apply -f final-project/k8s/rbac.yaml

TOKEN="$(kubectl -n "$NS" create token "$SA" --duration=24h)"

mkdir -p "$HOME/.kube"
kubectl config view --minify --raw > "$CONF"
chmod 600 "$CONF"

KUBECONFIG="$CONF" kubectl config unset users >/dev/null
KUBECONFIG="$CONF" kubectl config set-credentials "$SA" --token="$TOKEN" >/dev/null
KUBECONFIG="$CONF" kubectl config set-context --current \
  --user="$SA" --namespace="$NS" >/dev/null

echo "==> $CONF authenticates as the $SA ServiceAccount in $NS"
echo -n "can patch deployments in $NS:  "; KUBECONFIG="$CONF" kubectl auth can-i patch deployments -n "$NS" || true
echo -n "can read secrets in $NS:       "; KUBECONFIG="$CONF" kubectl auth can-i get secrets -n "$NS" || true
echo -n "can create namespaces:         "; KUBECONFIG="$CONF" kubectl auth can-i create namespaces || true
echo -n "can delete nodes:              "; KUBECONFIG="$CONF" kubectl auth can-i delete nodes || true

