# PromQL Queries - Key Performance Indicators

## 1. Cluster Health

### CPU Usage % (cluster)
```promql
100 - (avg(rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)
```
### CPU Usage % by node
```promql
100 - (avg by(instance)(rate(node_cpu_seconds_total{mode="idle"}[5m])) * 100)
```
### Memory Usage %
```promql
(1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100
# cluster aggregated:
(1 - (sum(node_memory_MemAvailable_bytes) / sum(node_memory_MemTotal_bytes))) * 100
```
### Memory with avg_over_time (smoothed 1h)
```promql
avg_over_time((1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes))[1h:5m]) * 100
```
### Pod Status - Running vs Pending vs Failed
```promql
count by (phase) (kube_pod_status_phase)
sum(kube_pod_status_phase{phase="Running"})
count(kube_pod_container_status_waiting_reason{reason="CrashLoopBackOff"})
```
### Pod Restarts (5m)
```promql
increase(kube_pod_container_status_restarts_total[5m])
rate(kube_pod_container_status_restarts_total[15m]) * 60 * 5
```

## 2. Application Performance

### Request Rate
```promql
sum(rate(http_requests_total[5m]))
sum(rate(http_requests_total[5m])) by (job, handler)
```
### Error Rate (5xx)
```promql
sum(rate(http_requests_total{code=~"5.."}[5m])) / sum(rate(http_requests_total[5m])) * 100
```
### Latency - Histogram Quantiles (requires histogram metrics)
```promql
# p95
histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le))
# p99 by job
histogram_quantile(0.99, sum by(le, job)(rate(http_request_duration_seconds_bucket[5m])))
```
### Latency - avg_over_time vs rate
```promql
# Instant avg latency (sum / count)
rate(http_request_duration_seconds_sum[5m]) / rate(http_request_duration_seconds_count[5m])

# Smoothed with avg_over_time (good for Grafana stat panels)
avg_over_time(http_request_duration_seconds_sum[5m]) / avg_over_time(http_request_duration_seconds_count[5m])

# Alternative: irate for spiky traffic (last 2 samples)
irate(http_requests_total[5m])
```

### Apdex / SLO Burn
```promql
# Availability SLO (99.9%)
sum(rate(http_requests_total{code!~"5.."}[5m])) / sum(rate(http_requests_total[5m]))
```

## 3. Network & Storage

### Network Bandwidth
```promql
sum(rate(node_network_receive_bytes_total{device!~"lo|veth.*"}[5m])) by (instance)
sum(rate(node_network_transmit_bytes_total{device!~"lo|veth.*"}[5m])) by (instance)
```

### Network Errors
```promql
rate(node_network_receive_errs_total[5m]) > 0
rate(node_network_transmit_drop_total[5m])
```

### Disk / Filesystem
```promql
100 - (node_filesystem_avail_bytes{fstype!~"tmpfs|overlay"} / node_filesystem_size_bytes * 100)
# Predict disk full in 4h
predict_linear(node_filesystem_avail_bytes{fstype!~"tmpfs"}[1h], 4*3600) < 0
```

### PVC Usage
```promql
(kubelet_volume_stats_capacity_bytes - kubelet_volume_stats_available_bytes) / kubelet_volume_stats_capacity_bytes * 100
topk(5, kubelet_volume_stats_used_bytes)
node_disk_io_time_seconds_total
rate(node_disk_read_bytes_total[5m])
rate(node_disk_written_bytes_total[5m])
```

## 4. PromQL Functions Deep Dive

| Function | Use Case | Example |
|----------|----------|---------|
| `rate()` | Per-second avg over time (counter) | `rate(http_requests_total[5m])` |
| `irate()` | Instant rate (last 2 points) - spiky data | `irate(node_cpu_seconds_total[5m])` |
| `increase()` | Total increase over time | `increase(kube_pod_container_status_restarts_total[1h])` |
| `avg_over_time()` | Smoothed gauge avg | `avg_over_time(node_memory_MemAvailable_bytes[1h])` |
| `histogram_quantile()` | Latency percentiles | `histogram_quantile(0.95, sum(rate(..._bucket[5m])) by(le))` |
| `predict_linear()` | Forecast | `predict_linear(node_filesystem_avail_bytes[1h], 3600*4)` |
| `topk()` / `bottomk()` | Top N | `topk(5, sum(rate(...)) by(pod))` |
| `label_replace()` | Rewrite labels | `label_replace(up, "instance","$1","instance","(.*):.*")` |

## 5. PromQL vs SQL (Grafana)

| SQL Concept | PromQL Equivalent |
|-------------|------------------|
| `SELECT avg(cpu) GROUP BY instance` | `avg by(instance)(rate(node_cpu_seconds_total[5m]))` |
| `WHERE status='500'` | `{code=~"5.."}` label matcher |
| `AVG OVER last 1h` | `avg_over_time(metric[1h])` |
| `PERCENTILE 95` | `histogram_quantile(0.95, ...)` |
| `JOIN` | `* on(label) group_left` / `group_right` |
| `ORDER BY LIMIT 5` | `topk(5, metric)` |

Grafana SQL-like queries: If using Grafana with Postgres/MySQL datasource you can write `SELECT time, value FROM metrics WHERE ...` but for Prometheus you MUST use PromQL. Grafana's "SQL" mode for Prometheus is just a builder that still generates PromQL.

## 6. Recording Rules Optimization

For heavy queries, precompute via recording rules (see `recording-rules.yaml`):
```promql
# Instead of querying this every dashboard load:
sum(rate(http_requests_total[5m])) by (job)

# Define recording rule:
record: job:http_requests:rate5m
expr: sum(rate(http_requests_total[5m])) by (job)

# Then query the precomputed series:
job:http_requests:rate5m
```
