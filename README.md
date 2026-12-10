# DevOps Engineer Assessment

A small FastAPI service that is built, tested, scanned, containerized, published to GHCR, deployed to AWS EC2 through GitHub Actions and AWS Systems Manager, deployed separately to Kubernetes, and monitored with Prometheus, Grafana, Loki, Grafana Alloy, Node Exporter, and cAdvisor.

## Repository Highlights

- FastAPI application with `/`, `/health`, and `/metrics`
- Structured JSON logging to stdout
- Prometheus request, error, and latency metrics
- Multi-stage non-root Docker image with health check
- Pull request CI: Ruff, pytest + coverage, Hadolint, ShellCheck, Docker build, Trivy scan
- Main branch CI/CD: multi-architecture image build, GHCR push, AWS OIDC authentication, SSM deployment, health smoke test, rollback path
- Terraform-provisioned EC2, IAM instance profile, security group, CloudWatch log group, and S3 remote state
- Kubernetes Deployment with 2 replicas, probes, resources, security context, Service, ConfigMap, Secret, and CPU HPA
- Prometheus/Grafana/Loki/Alloy/Node Exporter/cAdvisor monitoring stack
- `system_health.sh` Linux health automation with thresholds, JSON output, exit codes, rotation, ShellCheck, and cron example

## Quick Start — Local Deployment

```bash
git clone https://github.com/rijvirahat/devops-engineer-assessment.git
cd devops-engineer-assessment

cp .env.example .env
docker compose \
  -f docker-compose.yml \
  -f docker-compose.monitoring.yml \
  up -d --build
```

Verify the application:

```bash
curl http://localhost:8080/
curl http://localhost:8080/health
```

Access locally:

- Application: `http://localhost:8080`
- Grafana: `http://localhost:3100`

## 1. Prerequisites

Install the following on the machine used for local execution:

- Git
- Docker Engine and Docker Compose plugin
- Python 3.12+
- `kubectl` and access to a Kubernetes cluster for the Kubernetes section
- Terraform for the AWS infrastructure section
- AWS CLI configured with an AWS account for Terraform testing
- ShellCheck for validating the health script

Clone the repository:

```bash
git clone https://github.com/rijvirahat/devops-engineer-assessment.git
cd devops-engineer-assessment
```

## 2. Application

### Local Python run

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python -m app.main
```

Useful endpoints:

```text
GET http://localhost:8080/
GET http://localhost:8080/health
GET http://localhost:8080/metrics
```

Runtime configuration is supplied through environment variables:

| Variable | Default | Purpose |
|---|---:|---|
| `APP_PORT` | `8080` | HTTP listening port |
| `LOG_LEVEL` | `INFO` | Application log level |
| `ENVIRONMENT` | `development` | Runtime environment label |
| `APP_VERSION` | `1.0.0` | Version reported by the API/logs |

The application writes structured JSON logs to stdout and handles graceful shutdown through the FastAPI lifespan handler.

### Tests

```bash
pytest -v
```

Coverage used in CI:

```bash
pytest --cov=app --cov-report=term-missing --cov-report=xml
```

## 3. Docker and Docker Compose

Build and run the application:

```bash
docker compose up -d --build
```

Verify:

```bash
curl http://localhost:8080/
curl http://localhost:8080/health
```

The Dockerfile uses a pinned Alpine-based Python image, a multi-stage build, a non-root runtime user, a container health check, and a minimal runtime dependency set. The application container is resource constrained in Compose and configured with `restart: unless-stopped`.

## 4. CI/CD

### Pull Request Pipeline

Every pull request to `main` runs:

1. Ruff linting
2. pytest with coverage
3. Hadolint Dockerfile linting
4. ShellCheck for shell scripts
5. Docker image build
6. Trivy image scan, failing on CRITICAL vulnerabilities

![Pull Request CI checks](docs/evidence/cicd-pr-checks.png)


### Main Branch Pipeline

A push to `main`:

1. Builds a multi-platform image for `linux/amd64` and `linux/arm64`
2. Uses Buildx/GitHub Actions cache
3. Tags the image with both a semantic version and Git SHA
4. Pushes to GitHub Container Registry (GHCR)
5. Authenticates to AWS using GitHub OIDC; no long-lived AWS access key is stored in GitHub
6. Deploys the new image to EC2 using AWS Systems Manager
7. Executes a `/health` smoke test against the deployed service
8. Runs the rollback step automatically if the smoke test fails

**Multi-architecture build and push**

![Multi-architecture image build](docs/evidence/cicd-multiarch-build.png)

**EC2 deployment through AWS OIDC and Systems Manager**

![EC2 deployment workflow](docs/evidence/cicd-ec2-deployment.png)

**Production smoke test**

![Successful smoke test](docs/evidence/cicd-smoke-test.png)

**Published GHCR versions**

![GHCR semantic and SHA tags](docs/evidence/ghcr-image-tags.png)


Example image naming:

```text
ghcr.io/rijvirahat/devops-engineer-assessment:1.0.5
ghcr.io/rijvirahat/devops-engineer-assessment:sha-<git-sha>
```

## 5. AWS Infrastructure with Terraform

Terraform is located under `terraform/`.

### Configure and validate

```bash
cd terraform
terraform init
terraform fmt -check
terraform validate
terraform plan
```

Apply:

```bash
terraform apply
```

Destroy when the assessment environment is no longer required:

```bash
terraform destroy
```

### Infrastructure created

The assessment environment uses:

- AWS region: `ap-southeast-2`
- EC2 `t3.micro`
- Default VPC/subnets for assessment simplicity
- Security group for the application and administrative access
- Encrypted gp3 root volume
- IAM instance profile with SSM and CloudWatch permissions
- AWS Systems Manager for deployment/administration
- CloudWatch log group `/devops-assessment/staging/app` with retention configured
- S3 remote Terraform state with versioning, encryption, public access blocking, and state locking
- GitHub Actions OIDC provider and deployment role

Terraform successfully created the current assessment instance and exposed the application on port `8080` during validation.

**Terraform apply evidence**

![Terraform apply](docs/evidence/terraform-apply-success.png)

**SSM managed instance**

![SSM instance online](docs/evidence/aws-ssm-instance-online.png)

**Remote Terraform state and CloudWatch logs**

![S3 remote state and CloudWatch log stream](docs/evidence/aws-s3-state-cloudwatch.png)

**Deployed application on EC2**

![Application running on EC2](docs/evidence/ec2-live-application.png)


## 6. Kubernetes Deployment

Kubernetes manifests are stored under `k8s/`.

Create the namespace and secret if they do not already exist:

```bash
kubectl create namespace devops-assessment
kubectl create secret generic devops-app-secret \
  -n devops-assessment \
  --from-literal=APP_SECRET_KEY='<secret-value>'
```

Apply the manifests:

```bash
kubectl apply -f k8s/configmap.yaml
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/hpa.yaml
```

Verify:

```bash
kubectl get pods -n devops-assessment
kubectl get service -n devops-assessment
kubectl get hpa -n devops-assessment
```

The Deployment uses:

```yaml
replicas: 2
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxUnavailable: 0
    maxSurge: 1
```

It also configures readiness/liveness probes on `/health`, CPU/memory requests and limits, non-root execution, a read-only root filesystem, no privilege escalation, and dropped Linux capabilities.

### Local access

The assessment uses a documented port-forward alternative instead of exposing an Ingress:

```bash
kubectl port-forward \
  -n devops-assessment \
  service/devops-app-service \
  8080:80
```

Then:

```bash
curl http://localhost:8080/
curl http://localhost:8080/health
```

### HPA

The HorizontalPodAutoscaler is CPU based:

```text
Minimum replicas: 2
Maximum replicas: 5
Target CPU utilization: 60%
```

### Rolling update and rollback

Deploy another image version:

```bash
kubectl set image deployment/devops-app \
  devops-app=ghcr.io/rijvirahat/devops-engineer-assessment:1.0.5 \
  -n devops-assessment

kubectl rollout status deployment/devops-app -n devops-assessment
```

Rollback:

```bash
kubectl rollout history deployment/devops-app -n devops-assessment
kubectl rollout undo deployment/devops-app -n devops-assessment
kubectl rollout status deployment/devops-app -n devops-assessment
```

The assessment demonstrated a successful update to `1.0.5` and rollback to `1.0.4`.

![Kubernetes HPA, rolling update and rollback](docs/evidence/kubernetes-hpa-rollout-rollback.png)


### Production EKS differences

For production on EKS I would replace the local port-forward flow with an Ingress backed by an AWS Application Load Balancer, terminate TLS with ACM, keep production secrets in AWS Secrets Manager or SSM Parameter Store, use workload-scoped AWS IAM integration rather than node-wide permissions, distribute replicas across Availability Zones, and use Karpenter or an equivalent node autoscaling mechanism. Amazon ECR could also replace GHCR for a fully AWS-native image path.

## 7. Observability Stack

The monitoring stack is defined in `docker-compose.monitoring.yml` and consists of:

- Prometheus
- Grafana
- Loki
- Grafana Alloy
- Node Exporter
- cAdvisor

Create a local `.env` file that is ignored by Git:

```text
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=<strong-password>
```

Start the application and monitoring stack:

```bash
docker compose \
  -f docker-compose.yml \
  -f docker-compose.monitoring.yml \
  up -d --build
```

Grafana is the only monitoring service exposed to the host:

```text
http://localhost:3100
```

**Grafana home**

![Grafana Home](docs/evidence/grafana-home.png)

Prometheus, Loki, Alloy, Node Exporter, and cAdvisor communicate over the Docker monitoring network without host port mappings.

### Metrics flow

Prometheus scrapes:

- `devops-task:8080/metrics`
- `node-exporter:9100/metrics`
- `cadvisor:8080/metrics`

Prometheus retention is explicitly configured for 7 days.

### Log flow

Grafana Alloy discovers Docker containers through `/var/run/docker.sock`, reads their logs, parses the application's structured JSON fields, and sends the logs to Loki. Loki retention is explicitly configured for 7 days.

Low-cardinality labels are used for values such as `level`, `environment`, `service`, and request `path`. High-cardinality values such as timestamps, arbitrary error text, IP addresses, and request IDs are intentionally not labels.

### Provisioning as code

Grafana data sources and dashboards are provisioned from repository files rather than manually configured in the UI.

The repository includes three dashboards:

1. **Application** - request rate, error rate, latency p50/p95/p99, and Loki application logs
2. **Host** - CPU, memory, disk, load, and network usage from Node Exporter
3. **Containers** - per-container CPU, memory, network, disk I/O, and memory usage relative to configured limit from cAdvisor

### Dashboard Screenshots

**Application dashboard**

![Grafana Application dashboard](docs/evidence/grafana-application-dashboard.png)

**Host dashboard**

![Grafana Host dashboard](docs/evidence/grafana-host-dashboard.png)

**Container dashboard**

![Grafana Containers dashboard](docs/evidence/grafana-container-dashboard.png)


### Investigating an error spike

If an error spike appears in Grafana, use Prometheus metrics to identify the affected time and endpoint, then inspect the same time range in the Loki log panel and filter by container, path, or error level. If application logs do not explain the problem, review Node Exporter and cAdvisor metrics for host or container resource pressure.

```text
Grafana -> Prometheus -> Loki Logs -> Node Exporter/cAdvisor -> Root Cause
```

### Alerts

Four Prometheus alert rules are included:

| Alert | Threshold / duration | Reason |
|---|---|---|
| Application Down | `up == 0` for 1 minute | React quickly while ignoring a single failed scrape |
| High Application Error Rate | >5% for 5 minutes | Detect sustained failures without alerting on brief spikes |
| Host Disk Usage High | >80% for 5 minutes | Provide warning before disk exhaustion |
| Container Memory Near Limit | >85% for 5 minutes | Detect sustained memory pressure before OOM/limit exhaustion |

### Host access required by monitoring containers

- **Node Exporter:** mounts the host root filesystem read-only so host filesystem and OS statistics are visible from the container.
- **cAdvisor:** reads host cgroups, Docker state, `/sys`, `/var/run`, `/var/lib/docker`, and `/dev/kmsg`; privileged access is used only because cAdvisor requires low-level container/host resource information.
- **Alloy:** mounts the Docker socket read-only for Docker discovery and container log collection.

## 8. Linux Automation Script

The `scripts/system_health.sh` script collects:

- CPU usage
- Memory usage
- Disk usage
- Load average
- Top 5 processes by memory

Run:

```bash
./scripts/system_health.sh
```

JSON output:

```bash
./scripts/system_health.sh --json
```

Custom thresholds:

```bash
./scripts/system_health.sh --cpu 90 --mem 85 --disk 80
```

Default thresholds:

```text
CPU: 90%
Memory: 85%
Disk: 80%
```

Exit codes:

```text
0 = Healthy
1 = Warning
2 = Critical
```

The script appends timestamped results to `health_log.txt`, performs basic rotation when the file reaches its configured maximum size, uses `set -euo pipefail`, includes `--help`, and passes ShellCheck with no warnings.

Example cron entry to run every 5 minutes:

```cron
*/5 * * * * cd /var/www/devops-engineer-assessment && ./scripts/system_health.sh >> /var/log/system_health_cron.log 2>&1
```

## 9. Architecture

### CI/CD and EC2 deployment

```text
Developer
   |
   v
GitHub Pull Request
   |
   +--> Ruff / pytest / coverage
   +--> Hadolint / ShellCheck
   +--> Docker build / Trivy scan
   |
   v
Merge to main
   |
   v
GitHub Actions
   |
   +--> QEMU + Buildx
   +--> amd64 + arm64 image
   |
   v
GitHub Container Registry
   |
   v
GitHub OIDC -> AWS IAM Role
   |
   v
AWS Systems Manager
   |
   v
EC2 Docker Deployment
   |
   v
/health Smoke Test
   |
   +--> Success -> Release remains active
   |
   +--> Failure -> Restart previous image
```

### Kubernetes deployment flow

```text
GHCR Image
    |
    v
Kubernetes Deployment (2 replicas)
    |
    +--> Readiness / liveness probes
    +--> RollingUpdate: maxUnavailable=0, maxSurge=1
    +--> Resource requests / limits
    +--> Non-root security context
    |
    v
ClusterIP Service
    |
    v
Port Forward (assessment) / Ingress + ALB (production EKS)

HPA -> Deployment -> 2 to 5 replicas based on CPU
```

### Observability flow

```text
Application /metrics -----------+
                                |
Node Exporter ----------------->| Prometheus ----+
                                |                |
cAdvisor ---------------------->+                v
                                              Grafana
Docker container logs                           ^
        |                                       |
        v                                       |
Grafana Alloy -> JSON parsing -> Loki ----------+
```

## 10. Design Decisions

### Alpine instead of distroless

Alpine was selected because it keeps the image small while still providing a shell and package manager that make the assessment easier to debug. The runtime is nevertheless reduced through a multi-stage build, a non-root user, and a small dependency footprint. For a hardened production image, a distroless runtime would be worth considering if operational debugging requirements permit it.

### EC2 instead of ECS/EKS for the AWS assessment path

EC2 was selected because it demonstrates Terraform, IAM instance profiles, Systems Manager, Docker bootstrap, CloudWatch logging, deployment, smoke testing, and rollback without adding the cost and complexity of a managed container orchestration control plane. Kubernetes competency is demonstrated separately using the Kubernetes manifests. For a production platform with multiple services, ECS or EKS would generally provide stronger managed orchestration capabilities.

### Image tagging

Images are tagged with both a semantic release tag and an immutable Git SHA tag. Semantic tags are convenient for humans and release communication; SHA tags provide an exact mapping between source code and a deployed image.

### Secrets

No application or AWS secret is committed to Git. Grafana credentials come from environment variables. Kubernetes contains only a secret example in the repository; the real Secret is created outside Git. GitHub Actions obtains AWS credentials through OIDC rather than stored access keys.

### Loki labels

Only low-cardinality operational fields such as service, environment, level, and route path are promoted to labels. Values that grow without bound are left in the log body to avoid excessive Loki index cardinality.

## 11. Deployment and Rollback Strategy

A production release is promoted only after pull request checks pass. After merge, GitHub Actions builds and publishes the immutable image, obtains temporary AWS credentials through OIDC, and deploys the image to EC2 with SSM. The workflow then verifies `/health` externally.

Before replacing the running container, the deployment step records the previously running image. If the smoke test fails, the rollback step stops the failed container and restores the previous image. Kubernetes uses the same safety principle through readiness probes and RollingUpdate settings that keep an existing replica available while a replacement becomes ready; `kubectl rollout undo` provides an explicit rollback mechanism.

## 12. Security Considerations

- GitHub OIDC removes the need for long-lived AWS credentials in CI.
- EC2 uses an IAM instance profile and Systems Manager access rather than relying only on SSH.
- Docker images are scanned with Trivy and CRITICAL vulnerabilities fail PR CI.
- Dockerfile and shell code are checked with Hadolint and ShellCheck.
- The application container runs as a non-root user.
- Kubernetes disables privilege escalation, uses a read-only root filesystem, and drops Linux capabilities.
- Kubernetes secrets are not stored in plain Git.
- Grafana credentials are supplied through environment variables.
- Only Grafana is exposed from the observability stack; Prometheus, Loki, Alloy, Node Exporter, and cAdvisor stay on the internal Docker network.
- EC2 metadata requires IMDSv2 and the root EBS volume is encrypted.
- Production security groups should restrict administrative ingress to known networks or remove SSH entirely in favor of SSM.

## 13. Rough Monthly AWS Cost Estimate

This assessment environment is intentionally small. A rough always-on estimate for the demonstrated single-instance architecture is approximately:

| Component | Assumption | Approximate monthly cost |
|---|---|---:|
| EC2 | 1 x `t3.micro`, Linux, ~730 hours | ~$8-15 |
| EBS gp3 | 8 GB root volume | ~$1 |
| S3 Terraform state | Very small state file/version history | <$1 |
| CloudWatch Logs | Low-volume assessment/application logs | ~$0-5 |
| SSM / basic IAM / security groups | Standard usage | Usually negligible for this scale |
| **Estimated total** | Excluding significant outbound data transfer | **~$10-25/month** |

This is an order-of-magnitude planning estimate rather than a billing quote. Production cost would increase with traffic, data transfer, log volume, higher availability, load balancers, larger instances, backups, and managed Kubernetes services.

## 14. What I Would Improve With More Time

- Replace the assessment EC2 single-instance design with a highly available deployment across multiple Availability Zones.
- Add TLS and a production DNS name through Route 53 and ACM.
- Remove broad SSH exposure and use SSM-only administration.
- Tighten IAM resource scopes further where AWS APIs support resource-level authorization.
- Add signed images/SBOM generation and a policy gate in CI.
- Add integration/load tests and failure-injection tests for rollback.
- Add Alertmanager or Grafana notification contact points for actual alert delivery.
- Use an external production log/metric backend or durable object storage for longer retention.
- Add Kubernetes PodDisruptionBudget, topology spread constraints, NetworkPolicies, and external secrets integration.
- Add automated Terraform checks such as TFLint, Checkov/tfsec, and a plan workflow for infrastructure pull requests.

## 15. AI Tool Usage

AI assistance was used during the assessment as a productivity aid for reviewing configuration ideas, troubleshooting errors, refining documentation, and validating implementation steps. All generated suggestions were executed, tested, and adjusted against the actual environment before inclusion. I can explain the application, Docker configuration, CI/CD workflow, Terraform resources, Kubernetes manifests, monitoring queries, alert rules, and shell script included in this repository.

## 16. Evidence

Execution evidence is embedded directly in the relevant sections above. All screenshots are stored under `docs/evidence/` so the README renders them directly on GitHub.

---

**Repository:** `https://github.com/rijvirahat/devops-engineer-assessment`
