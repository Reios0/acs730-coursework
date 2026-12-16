#!/usr/bin/env bash
#
# create-cluster.sh -- build (or rebuild) the final-project kind cluster from nothing.
# The cluster lives in Docker on this workstation, so it does not survive
# a stop/start or a lab reset. Run from anywhere; it moves to the repo root.
# It prepares the cluster only. The pipeline deploys the application.

set -euo pipefail

CLUSTER="acs730-final"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  echo "==> Deleting the old $CLUSTER cluster"
  kind delete cluster --name "$CLUSTER"
fi

echo "==> Creating the $CLUSTER cluster"
kind create cluster --name "$CLUSTER" --config final-project/k8s/kind-config.yaml

# The mint script applies the Namespace, ServiceAccount, Role and RoleBinding
# from rbac.yaml, then writes the deployer kubeconfig.
bash final-project/scripts/mint-deployer-kubeconfig.sh

echo "==> Done. The pipeline deploys the app on the next merge to main."

