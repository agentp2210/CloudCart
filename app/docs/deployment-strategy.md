# Deployment Strategy & CI/CD Pipeline

This document describes the deployment strategy and CI/CD pipeline for the CloudCart application.

## Table of Contents

- [Overview](#overview)
- [CI/CD Pipeline](#cicd-pipeline)
- [Blue-Green Deployment Strategy](#blue-green-deployment-strategy)
- [Kubernetes Resources](#kubernetes-resources)
- [Operations Guide](#operations-guide)

---

## Overview

CloudCart uses **Azure DevOps Pipelines** for CI/CD and implements a **Blue-Green deployment strategy** using native Kubernetes resources for zero-downtime production releases.

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                              CI/CD FLOW                                       │
├──────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│   Code Push ──► CI Pipeline ──► Container Registry ──► Kubernetes Cluster   │
│                                                                              │
│   develop branch ───────────────────────────────────► Staging (auto)         │
│   main branch    ───────────────────────────────────► Production (approval)  │
│                                                                              │
└──────────────────────────────────────────────────────────────────────────────┘
```

---

## CI/CD Pipeline

### Pipeline Stages

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         CONTINUOUS INTEGRATION                               │
├─────────────┬─────────────┬─────────────┬──────────────┬───────────────────┤
│    Lint     │    Test     │    Build    │   Security   │      Push         │
│  (flake8)   │  (pytest)   │  (Docker)   │   (Trivy)    │     (ACR)         │
├─────────────┴─────────────┴─────────────┴──────────────┴───────────────────┤
│  ✓ Code style      ✓ Unit tests       ✓ Multi-stage    ✓ CVE scan         │
│  ✓ Complexity      ✓ Coverage ≥80%    ✓ Non-root       ✓ Block on HIGH    │
│  ✓ Bug patterns    ✓ JUnit reports    ✓ Artifact       ✓ JSON report      │
└─────────────────────────────────────────────────────────────────────────────┘
                                    │
                     ┌──────────────┴──────────────┐
                     │                             │
               develop branch                 main branch
                     │                             │
                     ▼                             ▼
            ┌───────────────┐            ┌───────────────────┐
            │    STAGING    │            │    PRODUCTION     │
            │  Auto-deploy  │            │  Manual Approval  │
            │  (blue only)  │            │  (blue-green)     │
            └───────────────┘            └───────────────────┘
```

### Stage Details

#### 1. Lint (Code Quality)

```yaml
Tools: flake8, flake8-docstrings, flake8-bugbear
Checks:
  - Syntax errors (E9, F63, F7, F82) - blocks on failure
  - Code complexity (max 10)
  - Line length (max 120)
```

#### 2. Test (Unit Tests & Coverage)

```yaml
Tools: pytest, pytest-cov
Requirements:
  - All tests must pass
  - Code coverage ≥ 80%
Outputs:
  - JUnit XML test results
  - HTML coverage report
```

#### 3. Build (Docker Image)

```yaml
Base: python:3.12-slim
Features:
  - Multi-stage build (builder → runtime)
  - Non-root user (UID 10001)
  - Health check endpoint
Tags:
  - $(Build.BuildId)
  - latest
```

#### 4. Security Scan (Vulnerability Assessment)

```yaml
Tool: Trivy
Scan: Docker image (OS + application dependencies)
Thresholds:
  - Critical vulnerabilities: 0 (blocks deployment)
  - High vulnerabilities: 0 (blocks deployment)
Output: JSON report (published as artifact)
```

#### 5. Push (Container Registry)

```yaml
Registry: Azure Container Registry (ACR)
Triggers: Only on main or develop branch
Images pushed:
  - cloudcart/app:$(Build.BuildId)
  - cloudcart/app:latest
```

### Quality Gates

| Gate | Threshold | Failure Action |
|------|-----------|----------------|
| Unit Tests | 100% pass rate | Block deployment |
| Code Coverage | ≥ 80% | Block deployment |
| Critical CVEs | 0 allowed | Block deployment |
| High CVEs | 0 allowed | Block deployment |
| Lint (Critical) | 0 errors | Block deployment |

### Branch Strategy

| Branch | Environment | Trigger | Approval |
|--------|-------------|---------|----------|
| `develop` | Staging | PR merge | Automatic |
| `main` | Production | PR merge | Manual (Azure DevOps Environment) |

---

## Blue-Green Deployment Strategy

### Why Blue-Green?

| Requirement | Blue-Green Solution |
|-------------|---------------------|
| Zero downtime | Service selector switch is atomic |
| Fast rollback | Patch service back to previous slot (~1 second) |
| Pre-release testing | Preview service tests inactive slot |
| Native Kubernetes | No service mesh or external tools needed |

### Architecture

```
                         ┌─────────────────────────────────────┐
                         │      cloudcart-service (main)       │
                         │      selector: slot=<active>        │
                         └──────────────────┬──────────────────┘
                                            │
            ┌───────────────────────────────┼───────────────────────────────┐
            │                               │                               │
            ▼                               │                               ▼
┌───────────────────────┐                   │                 ┌───────────────────────┐
│  cloudcart-preview    │                   │                 │   (traffic flows to   │
│  selector: slot=      │                   │                 │    active slot only)  │
│  <inactive>           │                   │                 │                       │
└───────────────────────┘                   │                 └───────────────────────┘
            │                               │
            │                               │
            ▼                               ▼
┌───────────────────────────┐   ┌───────────────────────────┐
│     BLUE SLOT             │   │     GREEN SLOT            │
│  ┌─────────────────────┐  │   │  ┌─────────────────────┐  │
│  │  Deployment         │  │   │  │  Deployment         │  │
│  │  cloudcart-blue     │  │   │  │  cloudcart-green    │  │
│  │  ┌─────┐ ┌─────┐    │  │   │  │  ┌─────┐ ┌─────┐    │  │
│  │  │ Pod │ │ Pod │    │  │   │  │  │ Pod │ │ Pod │    │  │
│  │  └─────┘ └─────┘    │  │   │  │  └─────┘ └─────┘    │  │
│  └─────────────────────┘  │   │  └─────────────────────┘  │
│  ┌─────────────────────┐  │   │  ┌─────────────────────┐  │
│  │  HPA (2-10 pods)    │  │   │  │  HPA (2-10 pods)    │  │
│  └─────────────────────┘  │   │  └─────────────────────┘  │
└───────────────────────────┘   └───────────────────────────┘
```

### Deployment Flow

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        PRODUCTION DEPLOYMENT FLOW                            │
└─────────────────────────────────────────────────────────────────────────────┘

Step 1: DETECT ACTIVE SLOT
┌──────────────────────────────────────────────────────────────────────────────┐
│  Read ConfigMap "bluegreen-state"                                            │
│  ├─ active-slot: "blue"  ──► Deploy to "green"                               │
│  └─ active-slot: "green" ──► Deploy to "blue"                                │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Step 2: DEPLOY TO INACTIVE SLOT
┌──────────────────────────────────────────────────────────────────────────────┐
│  kubectl apply -f deployment-<inactive>.yaml                                 │
│  kubectl apply -f hpa-<inactive>.yaml                                        │
│  kubectl rollout status deployment/cloudcart-<inactive> --timeout=300s       │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Step 3: HEALTH CHECK VIA PREVIEW SERVICE
┌──────────────────────────────────────────────────────────────────────────────┐
│  kubectl patch svc cloudcart-preview -p '{"spec":{"selector":{"slot":"<inactive>"}}}'
│  curl http://cloudcart-preview/health  ✓                                     │
│  curl http://cloudcart-preview/ready   ✓                                     │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Step 4: TRAFFIC SWITCH (Instant!)
┌──────────────────────────────────────────────────────────────────────────────┐
│  kubectl patch svc cloudcart-service \                                       │
│    -p '{"spec":{"selector":{"slot":"<inactive>"}}}'                          │
│                                                                              │
│ Traffic instantly routes to new deployment                               │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Step 5: UPDATE STATE
┌──────────────────────────────────────────────────────────────────────────────┐
│  kubectl patch configmap bluegreen-state \                                   │
│    -p '{"data":{"active-slot":"<new>","previous-slot":"<old>"}}'             │
│                                                                              │
│  Previous slot remains running for instant rollback                          │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Rollback Flow

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           ROLLBACK FLOW                                      │
└─────────────────────────────────────────────────────────────────────────────┘

Trigger: Automatic (on deployment failure) or Manual

┌──────────────────────────────────────────────────────────────────────────────┐
│  1. Read previous-slot from ConfigMap                                        │
│  2. Patch service selector back to previous-slot                             │
│  3. Traffic instantly routes to previous deployment                          │
│  4. Update ConfigMap                                                         │
└──────────────────────────────────────────────────────────────────────────────┘
```

---

## Kubernetes Resources

Note: the Kustomize setup was added at last minute for me to try out some local test. So it's not used in the pipeline

### Directory Structure

```
app/k8s/
├── base/                           # Base resources (shared)
│   ├── namespace.yaml              # Namespace: cloudcart
│   ├── configmap.yaml              # Blue-green state tracking
│   ├── deployment-blue.yaml        # Blue slot deployment
│   ├── deployment-green.yaml       # Green slot deployment
│   ├── service.yaml                # Main + Preview services
│   ├── hpa-blue.yaml               # Autoscaler for blue
│   ├── hpa-green.yaml              # Autoscaler for green
│   └── kustomization.yaml          # Base kustomization
│
└── overlays/                       # Environment-specific configs
    ├── dev/
    │   └── kustomization.yaml      # Dev: 1 replica, lower resources
    ├── staging/
    │   └── kustomization.yaml      # Staging: 2 replicas, HPA 2-5
    └── production/
        └── kustomization.yaml      # Prod: 3 replicas, HPA 3-10, higher resources
```

### Environment Comparison

| Setting | Dev | Staging | Production |
|---------|-----|---------|------------|
| Min Replicas | 1 | 2 | 3 |
| Max Replicas | 3 | 5 | 10 |
| CPU Request | 100m | 100m | 200m |
| CPU Limit | 500m | 500m | 1000m |
| Memory Request | 128Mi | 128Mi | 256Mi |
| Memory Limit | 256Mi | 256Mi | 512Mi |
| Log Level | DEBUG | INFO | WARNING |

### Resource Specifications

#### Deployments (Blue/Green)

| Setting | Value |
|---------|-------|
| Replicas | 2 (min via HPA) |
| CPU Request | 100m |
| CPU Limit | 500m |
| Memory Request | 128Mi |
| Memory Limit | 256Mi |
| Security Context | Non-root (UID 10001), read-only root FS |
| Probes | Liveness: /health, Readiness: /ready |

#### Horizontal Pod Autoscaler

| Setting | Value |
|---------|-------|
| Min Replicas | 2 |
| Max Replicas | 10 |
| CPU Target | 70% utilization |
| Memory Target | 80% utilization |
| Scale Up | Max 2 pods/60s |
| Scale Down | Min 1 pod/120s (stabilization: 300s) |

#### Services

| Service | Type | Purpose |
|---------|------|---------|
| `cloudcart-service` | ClusterIP | Main service (routes to active slot) |
| `cloudcart-preview` | ClusterIP | Preview service (routes to inactive slot) |

#### ConfigMap (bluegreen-state)

```yaml
data:
  active-slot: "blue"           # Current slot receiving traffic
  previous-slot: "green"        # Slot available for rollback
  last-switch: "2026-01-25..."  # Timestamp of last traffic switch
```

---

## Operations Guide

### Manual Traffic Switch

```bash
# Switch to GREEN slot
kubectl patch svc cloudcart-service -n cloudcart \
  -p '{"spec":{"selector":{"slot":"green"}}}'

# Switch to BLUE slot
kubectl patch svc cloudcart-service -n cloudcart \
  -p '{"spec":{"selector":{"slot":"blue"}}}'
```

### Check Current State

```bash
# View active slot
kubectl get configmap bluegreen-state -n cloudcart -o yaml

# View running pods by slot
kubectl get pods -n cloudcart -l app=cloudcart -L slot

# View services
kubectl get svc -n cloudcart
```

### Manual Rollback

```bash
# Get previous slot
PREVIOUS=$(kubectl get configmap bluegreen-state -n cloudcart \
  -o jsonpath='{.data.previous-slot}')

# Switch traffic back
kubectl patch svc cloudcart-service -n cloudcart \
  -p "{\"spec\":{\"selector\":{\"slot\":\"$PREVIOUS\"}}}"

# Verify
kubectl get pods -n cloudcart -l slot=$PREVIOUS
```

### Test New Deployment (Before Traffic Switch)

```bash
# The preview service always points to the inactive slot
kubectl port-forward svc/cloudcart-preview -n cloudcart 8080:80

# In another terminal
curl http://localhost:8080/health
curl http://localhost:8080/ready
```

### Troubleshooting

```bash
# Check pod status
kubectl get pods -n cloudcart -l app=cloudcart -o wide

# View pod logs
kubectl logs -n cloudcart -l slot=blue --tail=100

# Describe deployment
kubectl describe deployment cloudcart-blue -n cloudcart

# Check HPA status
kubectl get hpa -n cloudcart

# View events
kubectl get events -n cloudcart --sort-by='.lastTimestamp'
```

---

## Environment Configuration

| Environment | AKS Cluster | Resource Group | Namespace | Deployment Method |
|-------------|-------------|----------------|-----------|-------------------|
| Dev | cloudcart-dev-aks | cloudcart-dev-rg | cloudcart | Manual (see below) |
| Staging | cloudcart-staging-aks | cloudcart-staging-rg | cloudcart | Automated pipeline |
| Production | cloudcart-production-aks | cloudcart-production-rg | cloudcart | Automated pipeline + approval |

---

## Dev Environment Deployment

Unlike staging and production, the **dev environment does NOT use the CI/CD pipeline**. This allows for faster iteration and experimentation.

### Why Manual Deployment for Dev?

| Reason | Benefit |
|--------|---------|
| **Speed** | Instant deployment vs 5-10 min pipeline |
| **Flexibility** | Test changes without committing code |
| **Cost** | No pipeline runs for every experiment |
| **Iteration** | Rapid dev/test cycle |

---

### Option 1: Local Docker Compose (Recommended for Development)

Use Docker Compose for local development with hot-reload and Redis caching.

#### Prerequisites

```bash
# Ensure docker-compose.yml exists
cd app/
```

#### Start All Services

```bash
# Start application + Redis in background
docker compose up -d

# View logs
docker compose logs -f app

# Stop services
docker compose down
```

#### Test Locally

```bash
# Health check
curl http://localhost:5000/health

# Create order
curl -X POST http://localhost:5000/orders \
  -H "Content-Type: application/json" \
  -d '{"items": [{"name": "Test", "qty": 1}]}'

# View metrics
curl http://localhost:5000/metrics
```

#### Hot Reload

Code changes in `app.py` are automatically detected and reloaded (via `--reload` flag in docker-compose).

```bash
# Edit app.py
vim app.py

# Changes reflected immediately (no rebuild needed)
curl http://localhost:5000/health
```

#### Rebuild After Dependency Changes

```bash
# If you modified requirements.txt
docker-compose up -d --build
```

---

### Option 2: Direct kubectl Deployment to Dev AKS

Deploy directly to the dev AKS cluster for testing in a cloud environment.

#### Prerequisites

```bash
# Get AKS credentials
az aks get-credentials \
  --resource-group cloudcart-dev-rg \
  --name cloudcart-dev-aks

# Convert kubeconfig for Azure AD
kubelogin convert-kubeconfig -l azurecli

# Verify connection
kubectl get nodes
```

#### Build and Push Image

```bash
# Login to ACR
az acr login --name cloudcartdevacr

# Build image with git commit SHA tag
IMAGE_TAG=$(git rev-parse --short HEAD)
docker build -t cloudcartdevacr.azurecr.io/cloudcart/app:$IMAGE_TAG .

# Or use a custom tag
docker build -t cloudcartdevacr.azurecr.io/cloudcart/app:my-feature .

# Push to ACR
docker push cloudcartdevacr.azurecr.io/cloudcart/app:$IMAGE_TAG
```

#### Deploy to Dev Cluster

**Using Kustomize**

```bash
cd app/k8s

# Deploy all resources with dev overlay
kubectl apply -k overlays/dev/

# Check deployment status
kubectl rollout status deployment/cloudcart-blue -n cloudcart

# Watch rollout
kubectl rollout status deployment/cloudcart-blue -n cloudcart --watch

# View pods
kubectl get pods -n cloudcart -l app=cloudcart
```

**Deploy to other environments:**

```bash
# Staging
kubectl apply -k overlays/staging/

# Production
kubectl apply -k overlays/production/
```

#### Verify Deployment

```bash
# Check pods
kubectl get pods -n cloudcart -l app=cloudcart

# Check service
kubectl get svc -n cloudcart

# View logs
kubectl logs -n cloudcart -l app=cloudcart --tail=50 -f

```

---

### Dev Environment Workflow

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                        DEVELOPMENT WORKFLOW                                   │
└──────────────────────────────────────────────────────────────────────────────┘

Phase 1: LOCAL DEVELOPMENT (docker-compose)
┌──────────────────────────────────────────────────────────────────────────────┐
│  1. Edit code                  → vim app.py                                  │
│  2. Test locally               → docker-compose up                           │
│  3. Validate                   → curl http://localhost:5000/health           │
│  4. Iterate rapidly            → Changes hot-reload automatically            │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Phase 2: CLOUD TESTING (dev AKS)
┌──────────────────────────────────────────────────────────────────────────────┐
│  1. Build & push image         → docker build + docker push                 │
│  2. Deploy to dev cluster      → kubectl apply -k overlays/dev/             │
│  3. Test in cloud environment  → kubectl port-forward + curl                │
│  4. Verify integration         → Check with Redis, networking, etc.         │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Phase 3: STAGING (automated pipeline)
┌──────────────────────────────────────────────────────────────────────────────┐
│  1. Commit code                → git add . && git commit                     │
│  2. Push to develop            → git push origin develop                     │
│  3. Pipeline runs              → Lint, test, build, scan, deploy            │
│  4. Validate staging           → Test on staging environment                │
└──────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
Phase 4: PRODUCTION (automated pipeline + approval)
┌──────────────────────────────────────────────────────────────────────────────┐
│  1. Create PR to main          → GitHub/Azure DevOps PR                      │
│  2. Code review                → Team reviews changes                        │
│  3. Merge to main              → Triggers production pipeline                │
│  4. Approve deployment         → Manual approval in Azure DevOps             │
│  5. Blue-green deploy          → Zero-downtime release                       │
└──────────────────────────────────────────────────────────────────────────────┘
```

---

### Pipeline Variables

| Variable | Description |
|----------|-------------|
| `containerRegistry` | ACR name (cloudcart-acr) |
| `imageRepository` | Image path (cloudcart/app) |
| `tag` | Build ID for versioning |
| `minCodeCoverage` | Minimum coverage (80%) |
| `maxCriticalVulnerabilities` | Critical CVE threshold (0) |
| `maxHighVulnerabilities` | High CVE threshold (0) |
