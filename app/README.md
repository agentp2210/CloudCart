# CloudCart

A fictional e-commerce company.

## Docker Image Design

### Multi-Stage Build
- **Builder stage**: Installs Python dependencies with pip
- **Runtime stage**: Copies only the installed packages, excluding build tools and pip cache
- **Benefit**: Reduces final image size by ~30-40% compared to single-stage builds

### Security
- **Non-root user**: Application runs as `appuser` (UID 10001) instead of root
- **Minimal base**: Uses `python:3.12-slim` (~120MB) instead of full Python image (~1GB)
- **No cache files**: `--no-cache-dir` prevents pip cache from bloating the image
- **File ownership**: Application files are owned by the non-root user via `--chown`

### Production Readiness
- **Container-friendly logging**: Both access and error logs stream to stdout
- **Health checks**: Built-in `/health` endpoint monitoring (30s intervals)
- **Environment variables**: `PYTHONDONTWRITEBYTECODE` and `PYTHONUNBUFFERED` for clean logging

## Local Development

Use Docker Compose for local development with Redis caching

### Development Features
- **Hot reload**: Code changes are reflected automatically with `--reload` flag
- **Redis caching**: Redis available at `redis:6379` from app container
- **Volume mounts**: Source code mounted for live development
- **Persistent data**: Redis data survives container restarts

### Service URLs
- Application: http://localhost:5000
- Redis: localhost:6379
- Health check: http://localhost:5000/health

## CI/CD Pipeline

The application uses Azure DevOps for CI/CD.

> 📖 **Detailed Documentation**: See [docs/deployment-strategy.md](docs/deployment-strategy.md) for comprehensive pipeline and deployment documentation including operations guide.

### Pipeline Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         CONTINUOUS INTEGRATION                          │
├─────────────┬─────────────┬─────────────┬──────────────┬───────────────┤
│    Lint     │    Test     │    Build    │   Security   │     Push      │
│   (flake8)  │  (pytest)   │  (Docker)   │   (Trivy)    │    (ACR)      │
└──────┬──────┴──────┬──────┴──────┬──────┴──────┬───────┴───────┬───────┘
       │             │             │             │               │
       └─────────────┴─────────────┴─────────────┴───────────────┘
                                   │
                    ┌──────────────┴──────────────┐
                    │                             │
              develop branch                 main branch
                    │                             │
                    ▼                             ▼
           ┌───────────────┐           ┌───────────────────┐
           │    STAGING    │           │    PRODUCTION     │
           │  (Auto-deploy)│           │ (Manual Approval) │
           └───────────────┘           └─────────┬─────────┘
                                                 │
                                    ┌────────────┴────────────┐
                                    │     BLUE-GREEN DEPLOY   │
                                    ├─────────────────────────┤
                                    │ 1. Deploy to BLUE slot  │
                                    │ 2. Health checks        │
                                    │ 3. Switch traffic       │
                                    │ 4. GREEN = rollback     │
                                    └─────────────────────────┘
```

### Quality Gates

Deployments are blocked if any of these conditions are not met:

| Gate | Threshold | Action on Failure |
|------|-----------|-------------------|
| Unit Tests | All must pass | Block deployment |
| Code Coverage | ≥ 80% | Block deployment |
| Critical Vulnerabilities | 0 allowed | Block deployment |
| High Vulnerabilities | 0 allowed | Block deployment |
| Lint Errors (Critical) | 0 allowed | Block deployment |

### Deployment Strategy: Blue-Green (Native Kubernetes)

We use **Blue-Green deployment** with native Kubernetes resources for zero-downtime releases.

#### Architecture

```
                    ┌─────────────────────────────────────┐
                    │         Kubernetes Service          │
                    │       (cloudcart-service)           │
                    │   selector: slot=<active-slot>      │
                    └──────────────┬──────────────────────┘
                                   │
                    ┌──────────────┴──────────────┐
                    │                             │
           slot: blue                      slot: green
                    │                             │
        ┌───────────▼───────────┐   ┌─────────────▼─────────┐
        │   Deployment BLUE     │   │   Deployment GREEN    │
        │   (cloudcart-blue)    │   │   (cloudcart-green)   │
        │   ┌─────┐ ┌─────┐     │   │   ┌─────┐ ┌─────┐     │
        │   │ Pod │ │ Pod │     │   │   │ Pod │ │ Pod │     │
        │   └─────┘ └─────┘     │   │   └─────┘ └─────┘     │
        └───────────────────────┘   └───────────────────────┘
                  │                           │
        ┌─────────▼─────────┐       ┌─────────▼─────────┐
        │  HPA Blue         │       │  HPA Green        │
        │  (2-10 replicas)  │       │  (2-10 replicas)  │
        └───────────────────┘       └───────────────────┘
```

#### How It Works

1. **Two Deployments**: `cloudcart-blue` and `cloudcart-green` run side-by-side
2. **Service Selector**: Main service uses `slot` label to route traffic
3. **Deploy to Inactive**: New version deploys to whichever slot is NOT receiving traffic
4. **Preview Service**: Test new deployment via `cloudcart-preview` service before switch
5. **Traffic Switch**: `kubectl patch svc` changes selector to new slot (instant!)
6. **Rollback**: Patch service back to previous slot (instant!)

#### Kubernetes Resources

```
k8s/
├── base/                      # Shared base resources
│   ├── namespace.yaml
│   ├── configmap.yaml
│   ├── deployment-blue.yaml
│   ├── deployment-green.yaml
│   ├── service.yaml
│   ├── hpa-blue.yaml
│   ├── hpa-green.yaml
│   └── kustomization.yaml
└── overlays/                  # Environment-specific
    ├── dev/                   # 1 replica, debug logging
    ├── staging/               # 2 replicas, HPA 2-5
    └── production/            # 3 replicas, HPA 3-10
```

**Deploy with Kustomize:**

```bash
kubectl apply -k k8s/overlays/dev/        # Dev
kubectl apply -k k8s/overlays/staging/    # Staging
kubectl apply -k k8s/overlays/production/ # Production
```

#### Traffic Switch Command

The pipeline automates this, but you can manually switch traffic:

```bash
# Switch to GREEN slot
kubectl patch svc cloudcart-service -n cloudcart \
  -p '{"spec":{"selector":{"slot":"green"}}}'

# Switch to BLUE slot (rollback)
kubectl patch svc cloudcart-service -n cloudcart \
  -p '{"spec":{"selector":{"slot":"blue"}}}'

# Check current state
kubectl get configmap bluegreen-state -n cloudcart -o yaml
```

#### Benefits

- **Zero downtime**: Service selector change is atomic
- **Instant rollback**: Single kubectl patch command
- **Preview testing**: Test new version via preview service before going live
- **Native K8s**: No external tools or service mesh required
- **HPA per slot**: Each slot scales independently

#### Rollback Mechanism

Rollback is automatic on deployment failure or can be triggered manually:

```bash
# Automatic: Triggered if deployment health checks fail in pipeline
# Manual: Azure DevOps or kubectl

# View previous slot
kubectl get configmap bluegreen-state -n cloudcart \
  -o jsonpath='{.data.previous-slot}'

# Instant rollback (< 1 second)
kubectl patch svc cloudcart-service -n cloudcart \
  -p '{"spec":{"selector":{"slot":"<previous-slot>"}}}'
```

### Branch Strategy

| Branch | Trigger | Environment | Approval |
|--------|---------|-------------|----------|
| `develop` | PR merge | Staging | Automatic |
| `main` | PR merge | Production | Manual approval required |

### Running Tests Locally

```bash
# Install dev dependencies
pip install -r requirements-dev.txt

# Run linter
flake8 .

# Run tests with coverage
pytest tests/ --cov=. --cov-report=html

# View coverage report
open htmlcov/index.html
```

### Security Scanning

The pipeline uses **Trivy** for container vulnerability scanning:

- Scans Docker image for OS and application vulnerabilities
- Blocks deployment on CRITICAL or HIGH severity findings
- Results published as pipeline artifact for review

```bash
# Run locally
trivy image cloudcart/app:latest
```
