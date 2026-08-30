Write-Host "Port-forwarding Grafana, Prometheus, Alertmanager..." -ForegroundColor Cyan
Start-Process powershell -ArgumentList "-NoExit", "-Command", "kubectl port-forward -n monitoring svc/kps-grafana 3000:80"
Start-Process powershell -ArgumentList "-NoExit", "-Command", "kubectl port-forward -n monitoring svc/kps-kube-prometheus-stack-prometheus 9090:9090"
Start-Process powershell -ArgumentList "-NoExit", "-Command", "kubectl port-forward -n monitoring svc/kps-kube-prometheus-stack-alertmanager 9093:9093"
Write-Host "Grafana: http://localhost:3000 (admin/admin123)" -ForegroundColor Green
Write-Host "Prometheus: http://localhost:9090" -ForegroundColor Green
Write-Host "Alertmanager: http://localhost:9093" -ForegroundColor Green
