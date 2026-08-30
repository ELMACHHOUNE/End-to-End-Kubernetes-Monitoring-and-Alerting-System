# Deploy E2E Kubernetes Monitoring Stack on EKS (PowerShell)
# Prerequisites: kubectl, helm, aws cli configured

param(
  [string]$ClusterName = "my-eks-cluster",
  [string]$Region = "us-east-1"
)

$ErrorActionPreference = "Stop"

Write-Host "=== 1. Verify cluster access ===" -ForegroundColor Cyan
kubectl cluster-info
if ($LASTEXITCODE -ne 0) {
  Write-Host "Connecting to EKS..." -ForegroundColor Yellow
  aws eks update-kubeconfig --name $ClusterName --region $Region
}

Write-Host "`n=== 2. Create namespaces ===" -ForegroundColor Cyan
kubectl apply -f ../manifests/namespace.yaml

Write-Host "`n=== 3. Add Helm repo ===" -ForegroundColor Cyan
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

Write-Host "`n=== 4. Install kube-prometheus-stack (Prometheus + Grafana + Alertmanager + Node Exporter + KSM) ===" -ForegroundColor Cyan
helm upgrade --install kps prometheus-community/kube-prometheus-stack `
  --namespace monitoring `
  --values ../helm-values/values.yaml `
  --create-namespace `
  --wait --timeout 10m

Write-Host "`n=== 5. Apply custom PrometheusRules (alerts + recording) ===" -ForegroundColor Cyan
kubectl apply -f ../alerting/prometheus-rules.yaml
kubectl apply -f ../promql/recording-rules.yaml

Write-Host "`n=== 6. Import Grafana dashboards ===" -ForegroundColor Cyan
# Dashboards are auto-discovered via Grafana sidecar if labeled correctly.
# Create ConfigMaps manually for static import:
kubectl create configmap grafana-dashboard-cluster-health --from-file=../dashboards/cluster-health.json -n monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap grafana-dashboard-app-performance --from-file=../dashboards/app-performance.json -n monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap grafana-dashboard-network-storage --from-file=../dashboards/network-storage.json -n monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl label configmap grafana-dashboard-cluster-health grafana_dashboard=1 -n monitoring --overwrite
kubectl label configmap grafana-dashboard-app-performance grafana_dashboard=1 -n monitoring --overwrite
kubectl label configmap grafana-dashboard-network-storage grafana_dashboard=1 -n monitoring --overwrite

Write-Host "`n=== 7. Deploy demo app for metrics ===" -ForegroundColor Cyan
kubectl apply -f ../manifests/demo-app.yaml

Write-Host "`n=== 8. Verify ===" -ForegroundColor Cyan
kubectl get pods -n monitoring
kubectl get svc -n monitoring
kubectl get prometheusrule -n monitoring

Write-Host "`n=== DONE ===" -ForegroundColor Green
Write-Host "Port-forward Grafana: kubectl port-forward -n monitoring svc/kps-grafana 3000:80"
Write-Host "Then open http://localhost:3000  (admin / admin123)"
Write-Host "Port-forward Prometheus: kubectl port-forward -n monitoring svc/kps-kube-prometheus-stack-prometheus 9090:9090"
Write-Host "Port-forward Alertmanager: kubectl port-forward -n monitoring svc/kps-kube-prometheus-stack-alertmanager 9093:9093"
