#!/bin/bash
set -euo pipefail

echo "=== Cluster Teardown ==="
echo "This will remove all K3s apps, Istio, Gateway API CRDs, and uninstall K3s itself."
read -rp "Are you sure? (yes/N): " confirm
[[ "$confirm" == "yes" ]] || { echo "Aborted."; exit 0; }

# --- 1. Remove all app manifests ---
echo ""
echo "=== 1. Removing App Manifests ==="
for dir in apps/*/; do
  echo "  Deleting resources in: $dir"
  kubectl delete -f "$dir" --ignore-not-found
done

# --- 2. Remove Gateway resources ---
echo ""
echo "=== 2. Removing Gateway Resources ==="
kubectl delete -f gateway/ --ignore-not-found

# --- 3. Uninstall Istio via Helm ---
echo ""
echo "=== 3. Uninstalling Istio ==="
helm uninstall istiod -n istio-system || true
helm uninstall istio-base -n istio-system || true
kubectl delete namespace istio-system --ignore-not-found

# --- 4. Remove Gateway API CRDs ---
echo ""
echo "=== 4. Removing Gateway API CRDs ==="
kubectl delete -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.5.0/standard-install.yaml \
  --ignore-not-found || true

# --- 5. Uninstall K3s ---
echo ""
echo "=== 5. Uninstalling K3s ==="
if command -v k3s-uninstall.sh &>/dev/null; then
  k3s-uninstall.sh
else
  echo "  k3s-uninstall.sh not found — K3s may already be removed or installed differently."
fi

# --- 6. Clean up kubeconfig ---
echo ""
echo "=== 6. Cleaning Up Kubeconfig ==="
rm -f "$HOME/.kube/config"
rmdir "$HOME/.kube" 2>/dev/null || true

echo ""
echo "=== Teardown Complete ==="
echo "To bring the cluster back up, run: ./setup.sh"
