# Monitoring and Observability Strategy

This document describes the monitoring and observability strategy for the CloudCart application using Azure Monitor and Container Insights.

## Table of Contents

- [Architecture Overview](#architecture-overview)
- [Metrics Strategy](#metrics-strategy)
- [Alert Definitions](#alert-definitions)
- [Implementation Guide](#implementation-guide)

---

## Architecture Overview

CloudCart leverages Azure's native monitoring services:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          MONITORING STACK                                    │
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│  APPLICATION LAYER                                                           │
├─────────────────────────────────────────────────────────────────────────────┤
│  Flask App                                                                   │
│  ├─ /health endpoint       → Liveness/Readiness probes                      │
│  ├─ /ready endpoint        → Dependency health checks                       │
│  └─ /metrics endpoint      → Business metrics (orders)                      │
└─────────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│  KUBERNETES LAYER (AKS)                                                      │
├─────────────────────────────────────────────────────────────────────────────┤
│  ├─ Pods (cloudcart-blue, cloudcart-green)                                  │
│  ├─ Services (cloudcart-service, cloudcart-preview)                         │
│  ├─ Horizontal Pod Autoscaler (HPA)                                         │
│  └─ ConfigMaps (bluegreen-state)                                            │
└─────────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│  AZURE MONITOR STACK                                                         │
├─────────────────────────────────────────────────────────────────────────────┤
│  ├─ Container Insights      → Pod/Container metrics (CPU, Memory, Network)  │
│  ├─ Log Analytics Workspace → Logs, queries, KQL                            │
│  ├─ Metric Alerts           → Threshold-based alerting                      │
│  └─ Action Groups           → Email                                          │
└─────────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│  NOTIFICATION CHANNELS                                                       │
├─────────────────────────────────────────────────────────────────────────────┤
│  ├─ Email notifications (team distribution list)                            │
└─────────────────────────────────────────────────────────────────────────────┘
```

**Key Components:**
- **Container Insights**: Automatically collects infrastructure and container metrics
- **Log Analytics Workspace**: Stores 30 days of logs and metrics
- **Alert Rules**: KQL-based alerts with severity levels (Critical/High/Medium/Low)
- **Action Groups**: Email notifications to DevOps team

---

## Metrics Strategy

### Metric Categories

Following the **RED + USE** methodology:

### RED Metrics (Request-focused)
- **R**ate: Requests per second
- **E**rrors: Request failure rate
- **D**uration: Request latency

### USE Metrics (Resource-focused)
- **U**tilization: How busy is the resource
- **S**aturation: Queue depth or backpressure
- **E**rrors: Hardware/system errors

### Metrics Inventory

#### 1. Infrastructure Metrics (Auto-collected by Container Insights)

| Metric | Type | Source | Why | Scenario Covered |
|--------|------|--------|-----|------------------|
| `node_cpu_usage_percentage` | Gauge | Node-level | Cluster capacity planning | Detect node overload before pod eviction |
| `node_memory_working_set_percentage` | Gauge | Node-level | Memory pressure detection | Prevent OOM kills at node level |
| `node_disk_usage_percentage` | Gauge | Node-level | Disk space monitoring | Prevent log/storage exhaustion |
| `container_cpu_usage_millicores` | Gauge | Container | Per-pod CPU consumption | Identify resource-hungry containers |
| `container_memory_working_set_bytes` | Gauge | Container | Per-pod memory usage | Detect memory leaks or spikes |
| `container_cpu_usage_percentage` | Gauge | Container | CPU utilization vs limits | Right-size resource requests/limits |
| `container_memory_usage_percentage` | Gauge | Container | Memory utilization vs limits | Optimize memory allocation |
| `container_network_receive_bytes_per_second` | Counter | Container | Ingress traffic volume | Identify network bottlenecks |
| `container_network_transmit_bytes_per_second` | Counter | Container | Egress traffic volume | Monitor data transfer costs |

**Why these metrics matter:**
- **Capacity Planning**: Know when to scale nodes
- **Cost Optimization**: Right-size pods to avoid overprovisioning
- **Troubleshooting**: Quickly identify resource exhaustion issues

#### 2. Kubernetes Metrics (Auto-collected by Container Insights)

| Metric | Type | Source | Why | Scenario Covered |
|--------|------|--------|-----|------------------|
| `kube_pod_status_phase` | Gauge | Pod | Pod health state (Running/Pending/Failed) | Detect pod scheduling issues |
| `kube_pod_status_ready` | Gauge | Pod | Readiness state (0 or 1) | Monitor service availability |
| `kube_pod_container_status_restarts_total` | Counter | Container | Container restart count | Detect crashloop backoffs |
| `kube_deployment_status_replicas_available` | Gauge | Deployment | Available replicas vs desired | Track deployment health |
| `kube_deployment_status_replicas_unavailable` | Gauge | Deployment | Unavailable replica count | Identify rollout issues |
| `kube_hpa_status_current_replicas` | Gauge | HPA | Current replica count | Monitor autoscaling behavior |
| `kube_hpa_status_desired_replicas` | Gauge | HPA | Target replica count | Detect when HPA is scaling |
| `kube_hpa_spec_max_replicas` | Gauge | HPA | Maximum replica limit | Alert when hitting ceiling |

**Why these metrics matter:**
- **Availability**: Ensure pods are healthy and ready to serve traffic
- **Autoscaling**: Monitor HPA behavior and capacity limits
- **Deployment Safety**: Track blue-green slot health during deployments

#### 3. Application Metrics (Custom - Scraped from `/metrics` endpoint)

| Metric | Type | Source | Why | Scenario Covered |
|--------|------|--------|-----|------------------|
| `orders_total` | Counter | `/metrics` | Total orders created | Business throughput tracking |
| `orders_pending` | Gauge | `/metrics` | Current pending orders | Queue depth / backlog monitoring |

**Why these metrics matter:**
- **Business KPIs**: Track order volume trends
- **Queue Management**: Detect processing bottlenecks when pending orders accumulate
- **Revenue Correlation**: Orders directly correlate to business outcomes

#### 4. Application Health Metrics (Derived from Liveness/Readiness Probes)

| Metric | Type | Source | Why | Scenario Covered |
|--------|------|--------|-----|------------------|
| `probe_success` | Gauge | `/health` | Health check success rate | Application-level health |
| `probe_duration_seconds` | Gauge | `/health` | Health check latency | Detect slow health responses |

**Why these metrics matter:**
- **Service Health**: Know if the app is truly healthy beyond just "running"
- **Early Warning**: Slow health checks often precede crashes

---

## Alert Definitions

### Alert Philosophy

Alerts are designed using **symptom-based** rather than cause-based alerting:
- Alert on **user impact** (errors, latency) first
- Alert on **impending problems** (resource exhaustion) second
- Avoid "noisy" alerts that don't require action

### Alert Severity Levels

| Severity | Response Time | Examples |
|----------|---------------|----------|
| **Critical** | Immediate (page on-call) | Complete outage, data loss risk |
| **High** | Within 30 minutes | Degraded service, error spike |
| **Medium** | Within 2 hours | Resource warnings, approaching limits |
| **Low** | Next business day | Informational, trends |

### Critical Alerts (Page On-Call)

| # | Alert Name | Metric | Threshold | Impact |
|---|------------|--------|-----------|--------|
| 1 | **Zero Healthy Pods** | `kube_pod_status_ready` | HealthyPods == 0 for 2 min | Complete outage |
| 2 | **High Error Rate (5xx)** | HTTP 5xx responses | >5% error rate for 5 min | User-facing failures |
| 3 | **Failed Order Creation** | `orders_total` (failures) | >10% failure rate for 5 min | Revenue loss |
| 4 | **Pod Crash Loop** | `kube_pod_container_status_restarts_total` | >3 restarts in 10 min | Application instability |
| 5 | **High Memory Usage** | `container_memory_usage_percentage` | >90% for 3 min | Imminent OOM kill |
| 6 | **Health Check Failing** | `kube_pod_status_ready` | Any pod failing for 5 min | Pod not serving traffic |

### High Severity Alerts (30-minute SLA)

| # | Alert Name | Metric | Threshold | Impact |
|---|------------|--------|-----------|--------|
| 7 | **High Request Latency** | Request duration (p95) | >2s for 10 min | Poor user experience |
| 8 | **Request Rate Anomaly** | Requests per second | >200% or <50% of baseline | Traffic spike or drop |
| 9 | **High CPU Usage** | `container_cpu_usage_percentage` | >80% for 10 min | Performance degradation |
| 10 | **HPA at Maximum** | `kube_hpa_status_current_replicas` | Current == Max for 15 min | Cannot scale further |
| 11 | **Order Backlog** | `orders_pending` | >100 for 10 min | Processing bottleneck |

### Medium Severity Alerts (2-hour SLA)

| # | Alert Name | Metric | Threshold | Impact |
|---|------------|--------|-----------|--------|
| 12 | **Database Connection Failed** | Connection errors | >5 errors in 5 min | Backend dependency issue |
| 13 | **Redis Connection Failed** | Cache errors | >5 errors in 5 min | Cache unavailable |
| 14 | **High Network Traffic** | `container_network_receive_bytes_per_second` | >100 MB/min | Cost impact or DDoS |
| 15 | **Pod Not Scheduled** | `kube_pod_status_phase` | Pending >5 min | Insufficient resources |
| 16 | **Rollout Stalled** | `KubeEvents` (FailedCreate) | >3 events in 5 min | Deployment not progressing |
| 17 | **Node Disk Pressure** | `KubeNodeInventory` | DiskPressure >10 min | Risk of pod eviction |
| 18 | **Slow Order Processing** | Application logs | >10 slow requests in 5 min | User experience degradation |

### Low Severity Alerts (Informational)

| # | Alert Name | Metric | Threshold | Impact |
|---|------------|--------|-----------|--------|
| 19 | **Node Not Ready** | `KubeNodeInventory` | Not Ready >5 min | Capacity reduction |
| 20 | **Slow Image Pull** | `KubeEvents` (Pulling) | >2 minutes | Slow deployments |

---

## Runbook Examples

### Runbook: Zero Healthy Pods

**Alert:** CloudCart-ZeroHealthyPods  
**Severity:** Critical  
**Impact:** Complete service outage

#### Quick Diagnosis

```bash
# Check pod status
kubectl get pods -n cloudcart -l app=cloudcart

# Check which slot is active
kubectl get configmap bluegreen-state -n cloudcart -o yaml

# View recent events
kubectl get events -n cloudcart --sort-by='.lastTimestamp' | tail -20

# Check pod logs
kubectl logs -n cloudcart -l app=cloudcart --tail=100
```

#### Common Causes

| Cause | Indicator | Solution |
|-------|-----------|----------|
| Image pull failure | `ErrImagePull` or `ImagePullBackOff` | Verify ACR credentials, check image tag |
| Application crash | `CrashLoopBackOff` | Check logs, verify config, rollback |
| Resource exhaustion | `FailedScheduling` - "Insufficient cpu/memory" | Scale nodes or reduce requests |
| Failed health check | Event: `Unhealthy` | Check `/health` endpoint, verify dependencies |

#### Emergency Rollback (5 seconds)

```bash
# Get previous slot
PREVIOUS_SLOT=$(kubectl get configmap bluegreen-state -n cloudcart \
  -o jsonpath='{.data.previous-slot}')

# Switch traffic back
kubectl patch svc cloudcart-service -n cloudcart \
  -p "{\"spec\":{\"selector\":{\"slot\":\"$PREVIOUS_SLOT\"}}}"

# Verify
kubectl get pods -n cloudcart -l slot=$PREVIOUS_SLOT
```

---

### Runbook: Pod Crash Loop

**Alert:** CloudCart-PodCrashLoop  
**Severity:** Critical  
**Impact:** Service degradation, repeated restarts

#### Common Exit Codes

| Exit Code | Meaning | Common Cause | Solution |
|-----------|---------|--------------|----------|
| **137** | SIGKILL | OOM (Out of Memory) | Increase memory limit |
| **139** | SIGSEGV | Segmentation fault | Application bug, rollback |
| **1** | General error | Application crash | Check logs, verify config |
| **143** | SIGTERM | Graceful shutdown timeout | Increase terminationGracePeriod |

#### Fix OOM Issues

```bash
# Patch deployment to increase memory
kubectl patch deployment cloudcart-<slot> -n cloudcart \
  --type='json' -p='[
    {
      "op": "replace",
      "path": "/spec/template/spec/containers/0/resources/limits/memory",
      "value": "512Mi"
    }
  ]'
```

#### Rollback to Previous Image

```bash
# Get image from healthy slot
PREV_IMAGE=$(kubectl get deployment cloudcart-<other-slot> -n cloudcart \
  -o jsonpath='{.spec.template.spec.containers[0].image}')

# Apply to failing slot
kubectl set image deployment/cloudcart-<slot> \
  cloudcart=$PREV_IMAGE -n cloudcart
```

---

### Runbook: Emergency Blue-Green Rollback

**Use Case:** Any critical issue requiring immediate traffic switch

#### Quick Reference

```bash
# 1. Get current state
kubectl get configmap bluegreen-state -n cloudcart -o yaml

# 2. Switch to opposite slot
CURRENT=$(kubectl get configmap bluegreen-state -n cloudcart -o jsonpath='{.data.active-slot}')
NEW_SLOT=$([ "$CURRENT" == "blue" ] && echo "green" || echo "blue")

kubectl patch svc cloudcart-service -n cloudcart \
  -p "{\"spec\":{\"selector\":{\"slot\":\"$NEW_SLOT\"}}}"

# 3. Verify switch
kubectl get svc cloudcart-service -n cloudcart -o jsonpath='{.spec.selector}'

# 4. Check new slot health
kubectl get pods -n cloudcart -l slot=$NEW_SLOT
kubectl top pods -n cloudcart -l slot=$NEW_SLOT

# 5. Test service
kubectl run curl-test --image=curlimages/curl --rm -it --restart=Never \
  -n cloudcart -- curl -f http://cloudcart-service.cloudcart.svc.cluster.local:80/health
```
