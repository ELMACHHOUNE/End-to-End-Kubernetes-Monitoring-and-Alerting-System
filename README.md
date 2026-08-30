# End-to-End Kubernetes Monitoring and Alerting System

Complete Prometheus + Grafana + Alertmanager stack for EKS. Covers all 4 bootcamp requirements.

## Architecture

```
EKS Cluster
├── kube-prometheus-stack (Helm)
│   ├── Prometheus (metrics collection, 15d retention, 50Gi gp2)
│   ├── Grafana (visualization, 3 custom dashboards)
│   ├── Alertmanager (Slack/email/webhook routing)
│   ├── Node Exporter (DaemonsSet - node CPU/mem/disk/network)
│   └── Kube-State-Metrics (deployments, pods, PVCs, etc.)
├── Demo App (ServiceMonitor + annotations for scrape)
└── PrometheusRules (recording + alerting)
```

## Project Structure

```
helm-values/values.yaml      # Unified chart values (single install)
manifests/namespace.yaml     # monitoring + demo-app namespaces
manifests/demo-app.yaml      # Sample app with ServiceMonitor
alerting/prometheus-rules.yaml  # 12+ alerts: CPU, memory, pod, service, latency
alerting/alertmanager-config.yaml # Slack/email/webhook routing
dashboards/*.json             # 3 Grafana dashboards
promql/queries.md            # PromQL KPIs + PromQL vs SQL comparison
promql/recording-rules.yaml  # Precomputed recording rules
scripts/deploy.ps1/.sh       # One-click deploy
scripts/test-alerts.ps1      # Simulate failures
```

## Quick Start (EKS)

### Prerequisites
```powershell
aws --version; kubectl version --client; helm version
aws eks update-kubeconfig --name my-eks-cluster --region us-east-1
kubectl cluster-info
```

### 1. Deploy Prometheus for Metrics Collection
```powershell
# PowerShell
.\scripts\deploy.ps1 -ClusterName my-eks-cluster -Region us-east-1

# Or Bash/Linux
bash scripts/deploy.sh my-eks-cluster us-east-1
```

Manual alternative:
```powershell
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
kubectl apply -f manifests/namespace.yaml
helm upgrade --install kps prometheus-community/kube-prometheus-stack `
  -n monitoring -f helm-values/values.yaml --wait --timeout 10m

# Verify Node Exporter + KSM
kubectl get pods -n monitoring
kubectl get servicemonitor -n monitoring
kubectl get prometheus -n monitoring
```

Key configs in `helm-values/values.yaml`:
- `prometheus.prometheusSpec.additionalScrapeConfigs` - scrapes `prometheus.io/scrape: true` pods/services + blackbox
- `nodeExporter.enabled: true` - node-level metrics
- `kubeStateMetrics.enabled: true` - K8s objects
- `kubelet.serviceMonitor` - cAdvisor for container metrics (EKS-compatible)
- Storage: `gp2` 50Gi (change to `gp3` if EKS add-on)

### 2. Grafana Visualization

Access:
```powershell
.\scripts\port-forward.ps1
# Grafana: http://localhost:3000  admin / admin123
# Prometheus: http://localhost:9090
# Alertmanager: http://localhost:9093
```

Dashboards (auto-provisioned via Grafana sidecar + ConfigMap labels):

| Dashboard ID | File | Panels |
|--------------|------|--------|
| `cluster-health` | `dashboards/cluster-health.json` | CPU %, Memory %, Pods Running/CrashLoop, CPU/Mem by node, pod table, restarts |
| `app-performance` | `dashboards/app-performance.json` | Request rate, 5xx %, p95/p99 latency via `histogram_quantile`, avg_over_time |
| `network-storage` | `dashboards/network-storage.json` | RX/TX bandwidth, errors/drops, filesystem %, disk I/O, PV usage |

Import manually if sidecar missed: Grafana -> Dashboards -> Import -> upload JSON.

Features used: filters (template variables), transformations (organize), thresholds (green/yellow/red), unit formatting (percent, binBps, seconds).

### 3. PromQL Queries

See `promql/queries.md` for full list. Highlights:

```promql
# CPU with rate() - most important function
100 - (avg by(instance)(rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)

# Memory smoothed with avg_over_time()
avg_over_time((1 - node_memory_MemAvailable_bytes/node_memory_MemTotal_bytes)[1h:5m]) * 100

# Latency percentiles with histogram
histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le))
histogram_quantile(0.99, sum by(le, job)(rate(http_request_duration_seconds_bucket[5m])))

# Error rate
sum(rate(http_requests_total{code=~"5.."}[5m])) / sum(rate(http_requests_total[5m])) * 100

# Predict disk full
predict_linear(node_filesystem_avail_bytes[1h], 4*3600) < 0
```

Optimization: `promql/recording-rules.yaml` precomputes heavy queries (`job:http_requests:rate5m`, `instance:node_cpu:rate5m`, etc.) so dashboards query `job:http_requests:rate5m` instead of raw `sum(rate(...))`.

PromQL vs SQL: see comparison table in `promql/queries.md:85`.

### 4. Alerting with Prometheus & Alertmanager

Rules: `alerting/prometheus-rules.yaml` (PrometheusRule CRD, auto-loaded):

- **High CPU/memory**: `HighCpuUsage` (>80% 2m), `HighMemoryUsage` (>85% 3m)
- **Unresponsive services**: `ServiceDown` (`up==0`), `UnresponsiveService` (`probe_success==0`), `PodNotReady`
- **Error rates**: `HighErrorRate` (>5% 5xx), `HighLatency` (p95 >500ms), `PodCrashLooping`

Alertmanager: `helm-values/values.yaml:alertmanager.config` + `alerting/alertmanager-config.yaml`

- Route: `group_by: [alertname, cluster, service]`, `repeat_interval: 4h`
- Receivers: `#alerts` Slack (general), `#alerts-critical` + email for `severity=critical`, `webhook.site` for demo-app
- Inhibit: critical suppresses warning for same alertname

**Configure your channels:**
1. Slack: create incoming webhook -> replace `https://hooks.slack.com/services/...` in `helm-values/values.yaml:78`
2. Email: set `smtp_smarthost`, `to`, `from` -> better to use Secret
3. Webhook: replace `https://webhook.site/YOUR-UUID`

```powershell
helm upgrade kps prometheus-community/kube-prometheus-stack -n monitoring -f helm-values/values.yaml
kubectl apply -f alerting/prometheus-rules.yaml
```

**Test alerts:**
```powershell
.\scripts\test-alerts.ps1
# Or manually:
kubectl run stress --image=polinux/stress --restart=Never -n monitoring -- stress --vm 2 --vm-bytes 1G --timeout 300s
kubectl scale deployment demo-app --replicas=0 -n demo-app  # triggers ServiceDown
# Check Prometheus: http://localhost:9090/alerts
# Check Alertmanager: http://localhost:9093
```

## EKS Notes

- `kubeControllerManager` / `kubeScheduler` / `kubeEtcd` disabled - EKS managed control plane not scrapable.
- Kubelet requires `https://localhost:10250` proxy URL; ensure worker nodes allow 10250/10255.
- StorageClass: verify `kubectl get sc` - if `gp3` available, change `gp2` -> `gp3` in values.yaml.
- IAM: nodes need no extra perms; IRSA optional for Alertmanager SES/Slack.
- For production: move `adminPassword`, Slack URL, SMTP to `kubectl create secret` + `envFrom`, enable persistence, set `retention: 30d`.

## Verification Checklist

```powershell
kubectl get pods -n monitoring  # all Running
kubectl get pvc -n monitoring   # Bound
curl http://localhost:9090/-/healthy  # Prometheus ready
curl http://localhost:9090/api/v1/targets | jq  # all scrape jobs up
kubectl get prometheusrule -n monitoring  # rules loaded
# Grafana: check 3 dashboards show data (wait 2m after deploy)
# Alertmanager: check config is valid
```

## Cleanup
```powershell
helm uninstall kps -n monitoring
kubectl delete -f manifests/demo-app.yaml
kubectl delete namespace monitoring demo-app
```
