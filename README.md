# Infra Platform Project

[![CI](https://github.com/the-jodingo/infra-platform-project/actions/workflows/ci.yml/badge.svg)](https://github.com/the-jodingo/infra-platform-project/actions/workflows/ci.yml)

A small Python service delivered the way platform teams run production
workloads: Terraform builds the AWS network, an EKS cluster, and an ECR
repository; Jenkins tests, scans, and publishes the image; Argo CD deploys it
from Git; Prometheus and Grafana watch it.

You can run every part on your laptop for free (Parts A to C) before you
spend anything on AWS (Part D).

> **New to this stack?** Start with the
> [Junior DevOps runbook (PDF)](docs/junior-runbook.pdf): every phase with the
> why, the commands, what you should see, checkpoints, troubleshooting, a
> one-page cheat sheet, and a definition of done.

| Layer | Tools |
|---|---|
| Service | Python 3.12, standard library only: `/`, `/health`, `/ready`, `/metrics` |
| Container | Non-root image, read-only filesystem, health check |
| Infrastructure | Terraform: VPC (public and private subnets, NAT), EKS 1.36 with a managed node group, ECR, KMS |
| CI | GitHub Actions on every push and pull request: flake8, pytest, Terraform fmt/validate, Checkov, Helm lint + kubeconform, Trivy |
| Release | Jenkins: the same checks, then push to ECR and commit the new image tag |
| CD | GitOps with Argo CD: the pipeline commits the new image tag; Argo CD syncs it |
| Kubernetes | Helm chart: probes, resource limits, HPA, PodDisruptionBudget, preStop drain, zero-downtime rolling updates |
| Observability | Prometheus metrics, ServiceMonitor, alert rules, Grafana dashboard |

## Architecture

### How a release reaches the cluster

```mermaid
flowchart LR
    dev["Developer<br/>git push"] --> repo["GitHub<br/>infra-platform-project"]
    repo -- "webhook or poll" --> jenkins
    subgraph jenkins["Jenkins (ci/Jenkinsfile)"]
        t["flake8 + pytest"] --> tf["terraform fmt / validate<br/>Checkov"]
        tf --> b["docker build"]
        b --> tv["Trivy scan<br/>fail on HIGH/CRITICAL"]
        tv --> p["push image<br/>tag = build-commit"]
        p --> c["commit new tag to<br/>values-eks.yaml"]
    end
    p --> ecr[("Amazon ECR<br/>immutable tags")]
    c --> repo
    subgraph eks["Amazon EKS"]
        argo["Argo CD"] -- "sync Helm chart" --> app["Deployment infra-platform<br/>2 to 6 pods"]
        prom["Prometheus"] -- "scrape /metrics" --> app
        graf["Grafana"] --> prom
    end
    argo -- "watch" --> repo
    app -- "pull image" --> ecr
```

### What runs in AWS

```mermaid
flowchart TB
    user["Users"] -- "HTTP :80" --> nlb
    admin["You (kubectl)<br/>from cluster_admin_cidrs only"] -- "HTTPS" --> cp
    subgraph aws["AWS account"]
        cp["EKS control plane<br/>(managed by AWS)<br/>Secrets encrypted with KMS<br/>logs to CloudWatch"]
        ecr[("ECR repository<br/>scan on push, KMS")]
        subgraph vpc["VPC 10.30.0.0/16"]
            subgraph pub["Public subnets (2 AZs)"]
                nlb["Network Load Balancer<br/>(created by the Service)"]
                nat["NAT gateway"]
            end
            subgraph priv["Private subnets (2 AZs, /20 each)"]
                n1["Worker node<br/>t3.medium"]
                n2["Worker node<br/>t3.medium"]
            end
        end
    end
    nlb --> n1
    nlb --> n2
    cp --- n1
    cp --- n2
    n1 -- "pull images" --> nat
    n2 -- "pull images" --> nat
    nat --> ecr
```

### A rolling update, step by step

```mermaid
sequenceDiagram
    participant J as Jenkins
    participant G as GitHub
    participant A as Argo CD
    participant K as Kubernetes
    participant P as New pod
    J->>G: Commit image.tag = "42-abc1234"
    A->>G: Poll (every 3 min) and see the change
    A->>K: Apply the rendered Helm chart
    K->>P: Start 1 new pod (maxSurge 1)
    loop every 5 s
        K->>P: GET /ready
    end
    P-->>K: 200 ready
    K->>K: Send traffic to the new pod, then stop 1 old pod (SIGTERM)
    Note over K: Repeat until all pods run the new tag.<br/>maxUnavailable 0: capacity never drops.
```

## Repository layout

```text
.
├── app/sample-app/main.py          # the service (no third-party packages)
├── tests/test_app.py               # pytest: endpoints, readiness, metrics format
├── Dockerfile                      # non-root, numeric UID, health check
├── docker-compose.yml              # app + Prometheus + Grafana on your laptop
├── .github/workflows/ci.yml        # public CI checks on every push and pull request
├── ci/Jenkinsfile                  # release pipeline: checks, push to ECR, GitOps commit
├── infrastructure/                 # Terraform: VPC, EKS, node group, ECR, KMS, CI push policy
│   └── modules/networking/
├── deploy/
│   ├── helm/infra-platform/        # Helm chart + values-kind.yaml + values-eks.yaml
│   ├── argocd/application.yaml     # Argo CD Application (GitOps)
│   └── kind/kind-config.yaml
├── monitoring/                     # Prometheus config, alert rules, Grafana dashboard and provisioning
├── scripts/                        # setup.sh, deploy-kind.sh
├── docs/junior-runbook.pdf         # step-by-step runbook and cheat sheet for junior engineers
├── docs/postmortem-template.md
├── SECURITY.md                     # the controls this repo implements, and known gaps
└── Makefile                        # make help
```

## Step-by-step guide

### Part A: Run the service on your laptop

**A1. Get the code and the test tools.**

```bash
git clone https://github.com/the-jodingo/infra-platform-project.git
cd infra-platform-project
make setup && source .venv/bin/activate
```

**A2. Run it.**

```bash
make run
```

In another terminal:

```bash
curl localhost:8080/          # infra-platform dev running in development
curl localhost:8080/health    # {"status": "healthy", ...}
curl localhost:8080/metrics   # Prometheus text format
```

Stop it with `Ctrl+C`. The log shows a clean `shutdown` event.

**A3. Run the checks.**

```bash
make lint test
```

Expect 7 tests to pass.

### Part B: See the metrics in Prometheus and Grafana (Docker)

**B1. Start the stack.**

```bash
make compose-up
```

**B2. Send some traffic.**

```bash
for i in $(seq 1 300); do curl -s localhost:8080/ >/dev/null; curl -s localhost:8080/nope >/dev/null; sleep 0.2; done
```

**B3. Look at the results.**

- Prometheus at <http://localhost:9090>: *Status → Targets* shows `infra-platform` **UP**.
- Grafana at <http://localhost:3000> (admin / admin): open the dashboard
  **infra-platform overview** for request rate, error ratio, p95 latency, and
  status codes.

**B4. Fire an alert.** Stop the app with `docker compose stop app`. After about
one minute, Prometheus *Alerts* shows `InfraPlatformDown` firing. Start it
again with `docker compose start app`.

**B5. Stop the stack:** `make compose-down`.

### Part C: Run it on Kubernetes on your laptop (kind + Helm)

**C1. Install the tools:** `brew install kind kubectl helm` (and Docker Desktop).

**C2. Create the cluster and deploy the chart.**

```bash
make kind-up
curl localhost:8080/health
kubectl -n infra-platform get deploy,svc,hpa,pods
```

The script builds the image, loads it into kind, installs metrics-server, and
installs the chart with `values-kind.yaml`.

**C3. Watch a zero-downtime rolling update.** In one terminal:

```bash
while true; do curl -s -o /dev/null -w "%{http_code}\n" localhost:8080/; sleep 0.2; done
```

In another, change the version and redeploy:

```bash
helm upgrade infra-platform deploy/helm/infra-platform -n infra-platform \
  -f deploy/helm/infra-platform/values-kind.yaml \
  --set monitoring.serviceMonitor.enabled=false --set monitoring.prometheusRule.enabled=false \
  --set environment=kind-v2
kubectl -n infra-platform rollout status deploy/infra-platform
```

The first terminal should print only `200`.

**C4. Add Prometheus and Grafana (optional, needs about 4 GB of free memory).**

```bash
make kind-up MONITORING=1
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

Open <http://localhost:3000> (admin / the password in
`monitoring/kube-prometheus-stack-values.yaml`).

**C5. Clean up:** `make kind-down`.

### Part D: Deploy to AWS (EKS + Argo CD)

> **Cost:** this part costs about $6 to $7 per day (see [Cost](#cost)). Do it
> in one sitting and destroy everything at the end.

**D1. Create a state bucket (one time).**

```bash
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
BUCKET=infra-platform-tfstate-$ACCOUNT
aws s3api create-bucket --bucket "$BUCKET" --region us-east-1
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms"},"BucketKeyEnabled":true}]}'
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

**D2. Write your settings.**

```bash
cd infrastructure
cp backend.hcl.example backend.hcl          # set bucket = your bucket name
cp terraform.tfvars.example terraform.tfvars
curl -s https://checkip.amazonaws.com       # put this IP + /32 in cluster_admin_cidrs
cd ..
```

**D3. Check, plan, and apply.**

```bash
make tf-check
make tf-plan
terraform -chdir=infrastructure apply tfplan
```

The cluster takes about 15 minutes. When it finishes:

```bash
$(terraform -chdir=infrastructure output -raw kubeconfig_command)
kubectl get nodes          # 2 nodes, STATUS Ready
```

**D4. Push the first image.**

```bash
REPO=$(terraform -chdir=infrastructure output -raw ecr_repository_url)
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin "${REPO%%/*}"
docker build --platform linux/amd64 -t "$REPO:v1" .
docker push "$REPO:v1"
```

Edit `deploy/helm/infra-platform/values-eks.yaml`: set `repository` to `$REPO`
and `tag` to `"v1"`. Commit and push. Argo CD deploys whatever this file says.

**D5. Install metrics-server and the monitoring stack.**

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.8.1/components.yaml
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace -f monitoring/kube-prometheus-stack-values.yaml
```

**D6. Install Argo CD and hand it the app.**

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deploy/argocd-server
kubectl apply -f deploy/argocd/application.yaml
```

**D7. Check the result.**

```bash
kubectl -n argocd get application infra-platform     # SYNC STATUS Synced, HEALTH Healthy
kubectl -n infra-platform get pods,svc,hpa
URL=$(kubectl -n infra-platform get svc infra-platform -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl "http://$URL/"                                  # infra-platform v1 running in eks
```

The load balancer DNS name can take 2 to 3 minutes to resolve.

To open the Argo CD UI:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8443:443   # https://localhost:8443, user admin
```

**D8. Run a failure drill.** Set `tag: "does-not-exist"` in `values-eks.yaml`,
commit, and push. Watch:

```bash
kubectl -n infra-platform get pods -w
```

The new pod goes to `ImagePullBackOff`. Because `maxUnavailable` is 0, the old
pods keep serving: `curl "http://$URL/"` still works. Revert the commit and
push; Argo CD rolls back. Write up what you saw with
[docs/postmortem-template.md](docs/postmortem-template.md).

### Part E: Automate releases with Jenkins

**E1. Plugins:** Pipeline, Git, Credentials Binding, AWS Credentials, JUnit,
Timestamper, Workspace Cleanup.

**E2. Agent tools:** `python3`, `docker`, `terraform`, `checkov`, and AWS CLI v2.

**E3. Credentials:**

| ID | Type | Value |
|---|---|---|
| `aws-ecr-push` | AWS Credentials | An IAM user with only the policy from `terraform -chdir=infrastructure output -raw ci_push_policy_arn` |
| `github-push` | Username with password | Your GitHub user and a fine-grained token with *Contents: read and write* on this repo |

**E4. Job:** *New Item → Pipeline → Pipeline script from SCM*, this repo,
branch `*/master`, script path `ci/Jenkinsfile`.

**E5. Release:** *Build with Parameters*, set `ECR_REPOSITORY` to the ECR URL,
tick `RELEASE`. The pipeline pushes the image, commits the new tag, and Argo
CD rolls it out within about 3 minutes.

### Part F: Save proof and tear down

**F1. Screenshots for `docs/`:** Grafana dashboard, Prometheus alert firing,
Argo CD app *Synced/Healthy*, the failure drill (`ImagePullBackOff` while
`curl` still works), and a green Jenkins stage view.

**F2. Tear down in this order.** The Service created a load balancer that
Terraform does not know about; delete it first, or `terraform destroy` hangs
on the VPC.

```bash
kubectl delete -f deploy/argocd/application.yaml
kubectl -n infra-platform delete svc infra-platform --ignore-not-found
helm uninstall monitoring -n monitoring
sleep 120   # let AWS delete the load balancer
terraform -chdir=infrastructure destroy
```

## Cost

Approximate us-east-1 list prices while Part D runs:

| Item | Price |
|---|---|
| EKS control plane (standard support) | $0.10 per hour |
| 2 × t3.medium worker nodes | about $0.042 per hour each |
| NAT gateway | about $0.045 per hour, plus data processed |
| Network Load Balancer | about $0.0225 per hour, plus capacity units |
| Public IPv4 addresses | about $0.005 per hour each |

That is roughly $0.27 per hour, or $6 to $7 per day. Parts A to C cost nothing.

## Design decisions

- **GitOps instead of `kubectl apply` from CI.** Jenkins never gets cluster
  credentials. It only pushes an image and commits a tag; Argo CD, running
  inside the cluster, pulls the change. Git history is the deploy log, and a
  rollback is a `git revert`.
- **Readiness and liveness are different checks.** `/ready` returns 503 once
  the process starts shutting down; `/health` only says the process is alive.
- **A preStop sleep before SIGTERM.** When a pod is deleted, Kubernetes removes
  it from the Service endpoints, but kube-proxy and the load balancer take a few
  seconds to notice. Readiness alone does not cover this: the app would exit
  while traffic is still on its way. The chart's 10-second `preStop` sleep keeps
  the pod serving through that window; then SIGTERM arrives, the server finishes
  its in-flight requests, and exits well inside the 30-second grace period.
- **Zero-downtime updates.** `maxUnavailable: 0` and `maxSurge: 1`, readiness
  gating, a PodDisruptionBudget, a preStop drain, and graceful SIGTERM handling.
- **Bounded metric labels.** Unknown paths share the label `other`, so a
  scanner hitting random URLs cannot create unlimited time series.
- **Least privilege for CI.** The `ci_push` policy can push to one ECR
  repository and nothing else.
- **Access entries, not aws-auth.** EKS access is managed through the API
  (`authentication_mode = "API"`), which Terraform can audit.
- **Immutable image tags.** A tag always means the same image, so what Argo CD
  deployed is never ambiguous.

See [SECURITY.md](SECURITY.md) for the full list of controls and known gaps.

## License

[MIT](LICENSE) © Joash Odingo
