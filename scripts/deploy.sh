#!/bin/bash
set -e
CLUSTER_NAME="${1:-my-eks-cluster}"
REGION="${2:-us-east-1}"

echo "=== 1. Verify cluster ==="
kubectl cluster-info || aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$REGION"

echo "=== 2. Namespaces ==="
kubectl apply -f ../manifests/namespace.yaml

echo "=== 3. Helm repo ==="
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

echo "=== 4. Install kube-prometheus-stack ==="
helm upgrade --install kps prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --values ../helm-values/values.yaml \
  --create-namespace --wait --timeout 10m

echo "=== 5. Apply rules ==="
kubectl apply -f ../alerting/prometheus-rules.yaml
kubectl apply -f ../promql/recording-rules.yaml

echo "=== 6. Dashboards ==="
for f in cluster-health app-performance network-storage; do
  kubectl create configmap grafana-dashboard-$f --from-file=../dashboards/$f.json -n monitoring --dry-run=client -o yaml | kubectl apply -f -
  kubectl label configmap grafana-dashboard-$f grafana_dashboard=1 -n monitoring --overwrite
done

echo "=== 7. Demo app ==="
kubectl apply -f ../manifests/demo-app.yaml

echo "=== Verify ==="
kubectl get pods -n monitoring
kubectl get svc -n monitoring

echo "Done. Grafana: kubectl port-forward -n monitoring svc/kps-grafana 3000:80"
