# Test alerts by simulating high load / failures
# Run each section separately and check Prometheus Alerts + Alertmanager

Write-Host "=== Test 1: High CPU Stress ===" -ForegroundColor Cyan
# Launches a pod that maxes CPU for 5m to trigger HighCpuUsage alert
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: stress-cpu
  namespace: monitoring
spec:
  containers:
  - name: stress
    image: polinux/stress
    command: ["stress"]
    args: ["--vm", "1", "--vm-bytes", "150M", "--vm-hang", "1", "--timeout", "300s"]
    resources:
      requests:
        cpu: 200m
        memory: 200Mi
  restartPolicy: Never
EOF
Write-Host "Wait 2-3m then check: kubectl port-forward svc/kps-kube-prometheus-stack-prometheus 9090 -> /alerts"
Write-Host "Cleanup: kubectl delete pod stress-cpu -n monitoring"

Write-Host "`n=== Test 2: High Memory Stress ===" -ForegroundColor Cyan
# Similar but memory heavy
kubectl run stress-mem --image=polinux/stress --namespace=monitoring --restart=Never -- stress --vm 2 --vm-bytes 1G --timeout 300s
Write-Host "Check HighMemoryUsage alert firing"

Write-Host "`n=== Test 3: Simulate Service Down (scale to 0) ===" -ForegroundColor Cyan
kubectl scale deployment demo-app --replicas=0 -n demo-app
Write-Host "Wait 2m -> ServiceDown / PodNotReady should fire"
Write-Host "Restore: kubectl scale deployment demo-app --replicas=2 -n demo-app"

Write-Host "`n=== Test 4: Generate 5xx errors (if demo-app supports) ===" -ForegroundColor Cyan
# Requires app that exposes http_requests_total; else use promtool
Write-Host "Curl loop to generate errors: while(1) { curl -s http://demo-app.demo-app:8080/error; Start-Sleep 1 }"

Write-Host "`n=== Test 5: Verify Alertmanager receivers ===" -ForegroundColor Cyan
Write-Host "Alertmanager UI: kubectl port-forward -n monitoring svc/kps-kube-prometheus-stack-alertmanager 9093:9093 -> http://localhost:9093"
Write-Host "Check Slack #alerts channel, email, webhook.site"
Write-Host "Silence test: amtool silence add alertname=HighCpuUsage --alertmanager.url=http://localhost:9093"

Write-Host "`n=== Prometheus query checks ===" -ForegroundColor Cyan
Write-Host "Queries to validate before alerting:"
Write-Host "  up == 0"
Write-Host "  100 - (avg(rate(node_cpu_seconds_total{mode='idle'}[5m]))*100) > 80"
Write-Host "  kube_pod_container_status_waiting_reason{reason='CrashLoopBackOff'}"
