# CloudCart Infrastructure

## Architecture Overview (Using asciiflow.com)

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              Azure Subscription                              │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                    Resource Group: cloudcart-{env}-rg               │   │
│  │                                                                       │   │
│  │   ┌─────────────────────────────────────────────────────────────┐   │   │
│  │   │                Virtual Network (10.0.0.0/16)                 │   │   │
│  │   │                                                               │   │   │
│  │   │  ┌──────────────────┐  ┌──────────────────────────────────┐ │   │   │
│  │   │  │  AppGw Subnet    │  │     AKS Nodes Subnet (Private)   │ │   │   │
│  │   │  │  (Public)        │  │         10.0.1.0/24              │ │   │   │
│  │   │  │  10.0.8.0/24     │  │                                  │ │   │   │
│  │   │  │                  │  │  ┌────────┐  ┌────────┐          │ │   │   │
│  │   │  │  ┌────────────┐  │  │  │ Node 1 │  │ Node 2 │  (...)   │ │   │   │
│  │   │  │  │   App GW   │◄─┼──┼──┤  AKS   │  │  AKS   │          │ │   │   │
│  │   │  │  │   (LB)     │  │  │  └────────┘  └────────┘          │ │   │   │
│  │   │  │  └────────────┘  │  │       │           │              │ │   │   │
│  │   │  └───────┬──────────┘  └───────┼───────────┼──────────────┘ │   │   │
│  │   │          │                     │           │                 │   │   │
│  │   │          │              ┌──────┴───────────┴──────┐         │   │   │
│  │   │  ┌───────▼──────────┐   │   AKS Pods Subnet       │         │   │   │
│  │   │  │   Public IP      │   │      10.0.2.0/22        │         │   │   │
│  │   │  │   (Internet)     │   │                          │         │   │   │
│  │   │  └──────────────────┘   │  ┌─────┐ ┌─────┐ ┌─────┐│         │   │   │
│  │   │                         │  │Pod 1│ │Pod 2│ │Pod N││         │   │   │
│  │   │                         │  └─────┘ └─────┘ └─────┘│         │   │   │
│  │   │                         └─────────────────────────┘         │   │   │
│  │   └─────────────────────────────────────────────────────────────┘   │   │
│  │                                                                       │   │
│  │   ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐     │   │
│  │   │ Container       │  │    Key Vault    │  │  Log Analytics  │     │   │
│  │   │ Registry (ACR)  │  │   (Secrets)     │  │   Workspace     │     │   │
│  │   └─────────────────┘  └─────────────────┘  └─────────────────┘     │   │
│  └───────────────────────────────────────────────────────────────────────┘   │
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │               Resource Group: cloudcart-{env}-aks-nodes-rg          │   │
│  │                         (AKS Managed Node Resources)                 │   │
│  │   ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐     │   │
│  │   │  VM Scale Sets  │  │  Load Balancer  │  │   Managed Disks │     │   │
│  │   │  (Node Pools)   │  │   (Internal)    │  │   (OS/Data)     │     │   │
│  │   └─────────────────┘  └─────────────────┘  └─────────────────┘     │   │
│  └───────────────────────────────────────────────────────────────────────┘   │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Architecture Decisions

### 1. Networking

| Decision | Rationale |
|----------|-----------|
| **Azure CNI networking** | Provides full VNet integration for pods, enabling direct IP addressing and network policies |
| **Dedicated subnets** | Separates AKS nodes, pods, Application Gateway for security isolation |
| **NSGs per subnet** | Implements defense-in-depth with granular traffic control |

### 2. Compute (AKS)

| Decision | Rationale |
|----------|-----------|
| **Auto-scaling (2-5 nodes)** | Ensures high availability with minimum 2 nodes, scales to handle load spikes |
| **Multi-zone deployment** | Distributes nodes across 3 availability zones for resilience |
| **Separate node pools** | System pool for Kubernetes components, app pool for workloads - enables independent scaling |
| **Standard_D2s_v3 VMs** | Balanced compute (2 vCPU, 8GB RAM) suitable for containerized workloads |

### 3. Load Balancing

| Decision | Rationale |
|----------|-----------|
| **Application Gateway v2** | Layer 7 load balancer with WAF capability, SSL termination, and URL-based routing |
| **Health probes on /health** | Automatically removes unhealthy pods from rotation |
| **HTTP→HTTPS redirect** | Enforces TLS for all traffic |
| **Connection draining** | Graceful shutdown prevents dropped requests during deployments |

### 4. Security

| Decision | Rationale |
|----------|-----------|
| **Managed Identity** | Eliminates credential management; AKS uses identity for ACR pull |
| **Azure RBAC for AKS** | Integrates with Azure AD for cluster access control |
| **Key Vault integration** | Centralized secrets management with rotation support |
| **Workload Identity** | Enables pods to authenticate to Azure services without secrets |
| **Non-root containers** | Follows principle of least privilege |

### 5. State Management

| Decision | Rationale |
|----------|-----------|
| **Azure Blob Storage backend** | Native Azure solution, integrates with Azure RBAC |
| **Blob lease locking** | Prevents concurrent state modifications automatically |
| **Separate state resource group** | Isolates state storage from application resources |

## Prerequisites

1. **Azure CLI** installed and authenticated
2. **Terraform** >= 1.5.0
3. **kubectl** for Kubernetes management
4. **kubelogin** for Azure AD authentication to AKS
5. Azure subscription with required permissions

## Multi-Environment Setup

Each environment (dev, staging, production) has its own:
- **Resource Group**: `cloudcart-<env>-rg`
- **State File**: Isolated in separate blob paths
- **Configuration**: Environment-specific tfvars

### Environment Comparison

| Setting | Dev | Staging | Production |
|---------|-----|---------|------------|
| **Resource Group** | `cloudcart-dev-rg` | `cloudcart-staging-rg` | `cloudcart-production-rg` |
| **VNet CIDR** | `10.1.0.0/16` | `10.2.0.0/16` | `10.0.0.0/16` |
| **AKS Nodes** | 1-2 (B2s) | 2-4 (D2s_v3) | 3-10 (D4s_v3) |
| **App Replicas** | 1 | 2 | 3 |
| **ACR SKU** | Basic | Standard | Standard |
| **State Path** | `tfstate/dev/...` | `tfstate/staging/...` | `tfstate/production/...` |

## Getting Started

### 1. One-Time Setup

#### Create State Storage (shared across all environments)

```bash
# Create resource group for Terraform state
az group create --name cloudcart-tfstate-rg --location westeurope

# Create storage account
az storage account create \
  --name ewcloudcarttfstate \
  --resource-group cloudcart-tfstate-rg \
  --sku Standard_LRS \
  --encryption-services blob

# Create container
az storage container create \
  --name tfstate \
  --account-name ewcloudcarttfstate
```

#### Create Resource Groups (one per environment)

```bash
# Development
az group create --name cloudcart-dev-rg --location westeurope

# Staging
az group create --name cloudcart-staging-rg --location westeurope

# Production
az group create --name cloudcart-production-rg --location westeurope
```

### 2. Deploy an Environment

Each environment requires separate init and apply commands:

#### Development
```bash
# Initialize with dev backend
terraform init -backend-config=environments/backend-dev.hcl -reconfigure

# Plan
terraform plan -var-file=environments/dev.tfvars -out=dev.tfplan

# Apply
terraform apply dev.tfplan
```

#### Staging
```bash
# Initialize with staging backend
terraform init -backend-config=environments/backend-staging.hcl -reconfigure

# Plan
terraform plan -var-file=environments/staging.tfvars -out=staging.tfplan

# Apply
terraform apply staging.tfplan
```

#### Production
```bash
# Initialize with production backend
terraform init -backend-config=environments/backend-production.hcl -reconfigure

# Plan
terraform plan -var-file=environments/production.tfvars -out=production.tfplan

# Apply
terraform apply production.tfplan
```

### 3. Configure kubectl

```bash
# Dev
az aks get-credentials --resource-group cloudcart-dev-rg --name cloudcart-dev-aks

# Staging
az aks get-credentials --resource-group cloudcart-staging-rg --name cloudcart-staging-aks

# Production
az aks get-credentials --resource-group cloudcart-production-rg --name cloudcart-production-aks

# Verify connection
kubectl get nodes
```

### 4. Push Application Image

```bash
# Login to ACR (use appropriate ACR for environment)
az acr login --name <acr-name>

# Tag and push image
docker tag cloudcart/app:latest <acr-login-server>/cloudcart/app:latest
docker push <acr-login-server>/cloudcart/app:latest
```

## Directory Structure

```
infra/
├── main.tf                    # Main configuration, providers, root resources
├── variables.tf               # Input variable definitions
├── outputs.tf                 # Output value definitions
├── versions.tf                # Provider version constraints
├── backend.tf                 # Remote state configuration
├── terraform.tfvars.example   # Example variable values
├── environments/              # Environment-specific configurations
│   ├── dev.tfvars             # Development variables
│   ├── staging.tfvars         # Staging variables
│   ├── production.tfvars      # Production variables
│   ├── backend-dev.hcl        # Dev state backend config
│   ├── backend-staging.hcl    # Staging state backend config
│   └── backend-production.hcl # Production state backend config
├── modules/
│   ├── networking/            # VNet, subnets, NSGs
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── aks/                   # AKS cluster configuration
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── acr/                   # Container Registry
│       ├── main.tf
│       ├── variables.tf
│       └── outputs.tf
└── README.md                  # This file
```

## Assumptions

1. **Single region deployment** - Multi-region can be added via AKS Fleet or manual configuration
2. **Self-signed/placeholder SSL** - Production requires valid certificate in Key Vault
3. **Public AKS API** - For production, consider private cluster with VPN/ExpressRoute
4. **Standard ACR SKU** - No Premium required
5. **Azure AD available** - For RBAC integration and workload identity
6. **Azure CNI** - Pods can talk directly to other services in the VNet without NAT. 

## Cost Estimation Methodology

### Approach

I would use the **Azure Pricing Calculator** to get actual numbers when needed

### Key Cost Drivers

| Resource | Pricing Model | Estimation Method |
|----------|---------------|-------------------|
| **AKS** | Per-node VM pricing (control plane is free) | Count × VM hourly rate × hours/month |
| **Application Gateway v2** | Fixed + capacity units | Base cost + data processing + rules |
| **ACR** | SKU-based + storage | Monthly SKU cost + GB stored × rate |
| **VNet** | Mostly free | Peering and VPN Gateway add cost |
| **Log Analytics** | Per GB ingested | Estimate log volume × per-GB rate |
| **Public IP** | Per-hour + data transfer | Static IP hourly rate |
