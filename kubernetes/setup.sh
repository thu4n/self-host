#!/bin/bash
set -euo pipefail

echo "=== 1. Installing K3s (Disabling default Traefik) ==="
curl -sfL https://get.k3s.io | sh -s - --disable=traefik

echo "=== 2. Configuring Kubeconfig for Non-Root User ==="
mkdir -p "$HOME/.kube"
sudo cp /etc/rancher/k3s/k3s.yaml "$HOME/.kube/config"
sudo chown "$(id -u):$(id -g)" "$HOME/.kube/config"
chmod 600 "$HOME/.kube/config"

# Ensure the current session recognizes the configuration path
export KUBECONFIG="$HOME/.kube/config"

echo "=== 3. Waiting for Single-Node to be Ready ==="
kubectl wait --for=condition=Ready node/$(hostname | tr 'A-Z' 'a-z') --timeout=60s

echo "=== 4. Installing Kubernetes Gateway API CRDs ==="
kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.5.0/standard-install.yaml --force-conflicts

echo "=== 5. Installing Istio Base and Control Plane ==="
helm repo add istio https://istio-release.storage.googleapis.com/charts
helm repo update

helm install istio-base istio/base -n istio-system --set defaultRevision=default --create-namespace --wait
helm install istiod istio/istiod -n istio-system --wait

echo "=== Setup Complete! Istio core is running. ==="
echo "You can now declare your Ingress infrastructure directly using 'kind: Gateway' manifests."