# Incident Response Guide

## Scenario: Order API High Error Rate

### Alert Details

```
CRITICAL ALERT
Time: 2:47 AM
Alert: Order API - High Error Rate
Severity: Critical
Metrics: 23% 5xx responses
```

### Initial Context

| Information | Details |
|------------|---------|
| **Error spike started** | ~10 minutes ago (2:37 AM) |
| **Recent deployment** | 15 minutes ago (2:32 AM) |
| **CPU utilization** | Normal |
| **Memory utilization** | Normal |
| **Database connections** | Normal |
| **User reports** | "Unable to place orders" |

---

## Immediate Response (First 5 Minutes)

### 1. **Acknowledge & Assess**

Imform stakeholders regarding the incident

Navigate to: **Azure Portal → AKS Cluster → Insights → Containers**

```kusto
// Check pod health status
KubePodInventory
| where TimeGenerated > ago(5m)
| where Namespace == "cloudcart"
| summarize 
    TotalPods = count(),
    ReadyPods = countif(PodStatus == "Running" and PodReadyStatus == "True"),
    FailingPods = countif(PodStatus != "Running" or PodReadyStatus != "True")
    by PodLabel_slot_s
| project Slot = PodLabel_slot_s, TotalPods, ReadyPods, FailingPods
```

**Goal:** Identify which slot is experiencing issues.

---

### 2. **Identify Active Slot & Check Errors**

```kusto
// Get recent error logs from cloudcart namespace
ContainerLog
| where TimeGenerated > ago(15m)
| where Namespace == "cloudcart"
| where LogEntry contains "error" or LogEntry contains "exception" 
    or LogEntry contains "500" or LogEntry contains "order"
| extend Slot = PodLabel_slot_s
| summarize 
    ErrorCount = count(),
    SampleError = any(LogEntry)
    by Slot, bin(TimeGenerated, 1m)
| order by TimeGenerated desc
| take 50
```

**What This Shows:**
- Which slot is generating errors
- When errors started (correlate with deployment time)
- Sample error messages for quick diagnosis

**Goal:** Identify which deployment is failing and see error patterns.

---

### 3. **Verify Deployment Timing**

```kusto
// Check for recent deployment events
KubeEvents
| where TimeGenerated > ago(30m)
| where Namespace == "cloudcart"
| where Reason contains "Created" or Reason contains "Started" or Reason contains "Failed"
| project TimeGenerated, Reason, Message, ObjectKind
| order by TimeGenerated desc
```

**Look for:**
- Pod creation events ~15 minutes ago
- Any "Failed" or "Unhealthy" events

**Goal:** Confirm error spike timing correlates with deployment.

---

### 4. **Check Application Metrics**

```kusto
// Check order processing metrics
InsightsMetrics
| where TimeGenerated > ago(30m)
| where Namespace == "prometheus"
| where Name in ("orders_total", "orders_pending")
| extend Slot = tostring(Tags.slot)
| summarize Value = max(Val) by Name, Slot, bin(TimeGenerated, 1m)
| render timechart
```

**What This Tells You:**
- If `orders_total` flat during incident → requests not reaching order creation (5xx errors)
- If `orders_pending` spiking → processing bottleneck
- Compare metrics between blue and green slots

---

### 5. **Make Go/No-Go Decision**

```
Error Rate > 20% + Recent Deployment?
    ├─ YES → ROLLBACK IMMEDIATELY (proceed to Emergency Rollback)
    │
    └─ NO → Continue investigation (proceed to Investigation Approach)
```

**In this scenario:** 23% error rate + deployment 15 min ago = **ROLLBACK NOW**

---

## Emergency Rollback

### Using Azure DevOps Pipeline

#### Manual Rollback via Pipeline

**Open the pipeline and trigger Manual Rollback**

The pipeline can be re-run to execute the rollback stage:

via Portal:
```
1. Click "Run pipeline"
2. Select the stage: "Rollback Production"
3. Click "Run"
```

**Monitor Rollback Progress**

The pipeline will:
1. **Get AKS Credentials**
2. **Detect Current & Previous Slots** 
3. **Switch Traffic** 
4. **Verify Rollback** 
5. **Display Status** 


**Expected Result:** Error rate drops really quickly.

---

### Post-Rollback Validation (Azure Container Insights)

**Monitor error rate recovery:**

```kusto
// Azure Portal → AKS → Insights → Logs
ContainerLog
| where TimeGenerated > ago(5m)
| where Namespace == "cloudcart"
| where LogEntry contains "error" or LogEntry contains "500"
| extend Slot = PodLabel_slot_s
| summarize ErrorCount = count() by Slot, bin(TimeGenerated, 30s)
| render timechart
```

**Expected Result:** Error count drops to near zero for the $PREVIOUS slot.

**Check order processing is working:**

```kusto
// Verify orders are being created successfully
InsightsMetrics
| where TimeGenerated > ago(5m)
| where Namespace == "prometheus"
| where Name == "orders_total"
| extend Slot = tostring(Tags.slot)
| summarize OrderCount = max(Val) by Slot, bin(TimeGenerated, 30s)
| render timechart
```

**Expected Result:** `orders_total` should resume steady increase.

---

## Investigation Approach (Post-Rollback Analysis)

### Step 1: Collect Logs from Failed Deployment (Container Insights)

**Query all error logs from failed slot during incident window:**

```kusto
// Azure Portal → AKS → Insights → Logs
let incidentStart = datetime(2026-01-26 02:30:00);  // Adjust the incident time
let incidentEnd = datetime(2026-01-26 03:00:00);
let failedSlot = "green";  // The slot you rolled back from

ContainerLog
| where TimeGenerated between (incidentStart .. incidentEnd)
| where Namespace == "cloudcart"
| where PodLabel_slot_s == failedSlot
| where LogEntry contains "error" or LogEntry contains "exception" 
    or LogEntry contains "500" or LogEntry contains "order"
| project TimeGenerated, ContainerName, PodName, LogEntry
| order by TimeGenerated desc
| take 1000
```

---

### Step 2: Analyze Error Patterns (Container Insights)

**Count error types:**

```kusto
// Identify most common error types
let incidentStart = datetime(2026-01-26 02:30:00);
let incidentEnd = datetime(2026-01-26 03:00:00);
let failedSlot = "green";

ContainerLog
| where TimeGenerated between (incidentStart .. incidentEnd)
| where Namespace == "cloudcart"
| where PodLabel_slot_s == failedSlot
| where LogEntry matches regex @"(KeyError|ValueError|AttributeError|ConnectionError|TypeError)"
| extend ErrorType = extract(@"(KeyError|ValueError|AttributeError|ConnectionError|TypeError)", 1, LogEntry)
| extend ErrorDetail = extract(@"(KeyError|ValueError|AttributeError|ConnectionError|TypeError): ([^\n]+)", 2, LogEntry)
| summarize 
    Count = count(),
    FirstOccurrence = min(TimeGenerated),
    LastOccurrence = max(TimeGenerated),
    SampleLog = any(LogEntry)
    by ErrorType, ErrorDetail
| order by Count desc
```

**This immediately shows the root cause!**

---

### Step 3: Compare Environment Variables (kubectl Required)

**Note:** Container Insights does not store environment variables, so kubectl is needed here:

```bash
# Get current state
FAILED_SLOT="green"  # The slot that failed
WORKING_SLOT="blue"  # The working slot

# Export environment variables from both deployments
kubectl get deployment cloudcart-$FAILED_SLOT -n cloudcart \
  -o jsonpath='{.spec.template.spec.containers[0].env}' | jq > /tmp/env-failed.json

kubectl get deployment cloudcart-$WORKING_SLOT -n cloudcart \
  -o jsonpath='{.spec.template.spec.containers[0].env}' | jq > /tmp/env-working.json

# Compare
diff /tmp/env-working.json /tmp/env-failed.json
```

**Look for:**
- Missing environment variables
- Changed values (URLs, ports, feature flags)
- Typos in variable names

### Step 4: Compare Image Versions (Azure CLI)

```bash
# Check ACR for recent image deployments
az acr repository show-tags \
  --name cloudcartprodacr \
  --repository cloudcart-app \
  --orderby time_desc \
  --output table \
  | head -10
```

**Identify the failed and working image tags, then:**

```bash
# Get detailed image information
az acr repository show \
  --name cloudcartprodacr \
  --image cloudcart-app:v1.2.5 \
  --output table

# Compare manifest digests
az acr manifest list-metadata \
  --name cloudcart-app \
  --registry cloudcartprodacr \
  --output table
```

---

### Step 5: Correlate with Kubernetes Events (Container Insights)

```kusto
// Check for pod crashes, image pull issues, or OOM kills
KubeEvents
| where TimeGenerated > ago(30m)
| where Namespace == "cloudcart"
| where Reason in ("Failed", "BackOff", "Unhealthy", "OOMKilled", "Error")
| project TimeGenerated, Reason, Message, ObjectKind, Name
| order by TimeGenerated desc
```

**Look for patterns:**
- `OOMKilled` → Memory issues
- `BackOff` or `ImagePullBackOff` → Image problems
- `Unhealthy` → Health check failures

---

### Step 6: Review Code Changes (Git)

Open the last PR and look for changes

---

## Potential Root Causes

### 1. Code Bug in Order Processing Logic

**Likelihood:**: Very High

**Evidence Supporting This:**
- Error spike started exactly 5 minutes after deployment
- Errors specific to `/order` endpoint (not all endpoints)
- Resource metrics (CPU, memory) are normal
- Database connections normal (suggests not a DB issue)

---

### 2. Missing or Incorrect Environment Variable

**Likelihood:**: High

**Evidence Supporting This:**
- Deployment changed configuration
- Error affects all requests to `/order` endpoint
- Other endpoints might work fine

---

### 3. Incompatible Dependency Version

**Likelihood:**: Medium

**Evidence Supporting This:**
- Docker image rebuilt with updated dependencies
- Error might be in library code, not application code

---

## Mitigation Options

### Option 1: Immediate Rollback (Already Performed)

**Completed in Emergency Response**

**Pros:**
- Fastest resolution (5 seconds)
- Immediately restores service
- Zero downtime

**Cons:**
- Loses new features from failed deployment
- Doesn't fix underlying issue

**When to Use:** Error rate >10% and correlation with recent deployment

---

### Option 2: Hotfix and Redeploy

**Use Case:** Issue identified and fix is simple (e.g., missing environment variable, config typo)

**Step 1: Identify exact issue from Container Insights analysis**

**Step 2: Fix and rebuild image**
```bash
# Make the fix in code or configuration
# Build new image with hotfix tag
docker build -t cloudcartprodacr.azurecr.io/cloudcart-app:v1.2.5-hotfix .
docker push cloudcartprodacr.azurecr.io/cloudcart-app:v1.2.5-hotfix
```

**Step 3: Deploy hotfix to failed slot**
```bash
FAILED_SLOT="green"
kubectl set image deployment/cloudcart-$FAILED_SLOT \
  cloudcart=cloudcartprodacr.azurecr.io/cloudcart-app:v1.2.5-hotfix \
  -n cloudcart

# Wait for rollout
kubectl rollout status deployment/cloudcart-$FAILED_SLOT -n cloudcart
```

**Step 4: Validate with Container Insights**
```kusto
// Monitor for errors in hotfix deployment
ContainerLog
| where TimeGenerated > ago(5m)
| where Namespace == "cloudcart"
| where PodLabel_slot_s == "green"
| where LogEntry contains "error"
| summarize ErrorCount = count() by bin(TimeGenerated, 1m)
```

**Step 5: If validation passes, switch traffic back**
```bash
kubectl patch svc cloudcart-service -n cloudcart \
  -p '{"spec":{"selector":{"slot":"green"}}}'
```

**Pros:**
- Preserves new features
- Fixes root cause

**Cons:**
- Takes longer (~5-10 minutes)
- Requires accurate diagnosis

---

## Post-Incident Actions

### Immediate (Within 1 Hour)

Assuming an Incident Ticket has been created automatically

#### 1. Send Incident Update

Update the ticket and send an update to stakeholders with below info:
- The latest status (resolved)
- Resolution
- Root Cause Analysis
- Impact

---

### Short-Term

#### 2. Complete Root Cause Analysis

Assuming a template has already defined for RCA

#### 3. Identify Root Cause

**Investigation Checklist:**

- [ ] Review all logs from failed deployment
- [ ] Compare code changes between working and failed versions
- [ ] Run failed image in staging environment
- [ ] Reproduce error with specific test case
- [ ] Identify exact line of code or configuration causing issue
- [ ] Verify fix resolves issue without side effects

#### 4. Develop Permanent Fix

Colaborate with developers to ensure a hotfix is released succussfully


#### 5. Create/Update Runbooks

Add incident to runbooks as case study (assuming we already have one)

#### 6. Conduct Post-Incident Review Meeting

Hold a meeting with the team to review the incident and discuss the RCA
