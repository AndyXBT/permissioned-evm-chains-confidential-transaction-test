#!/usr/bin/env bash
# Installs Paladin 1.0.0 (3 Paladin + 3 Besu nodes) on a local kind cluster.
# Needs Docker, kind, kubectl and helm. Run from the repository root.
set -e
kind create cluster --name paladin --config paladin/kind.yaml
helm repo add paladin https://LFDT-Paladin.github.io/paladin --force-update
helm upgrade --install paladin-crds paladin/paladin-operator-crd --version 1.0.0
helm repo add jetstack https://charts.jetstack.io --force-update
helm install cert-manager --namespace cert-manager --version v1.16.1 jetstack/cert-manager --create-namespace --set crds.enabled=true
helm upgrade --install paladin paladin/paladin-operator --version 1.0.0 -n paladin --create-namespace
echo "Wait until all pods are Running: kubectl get pods -n paladin"
