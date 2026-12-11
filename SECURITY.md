# Security

## Reporting a vulnerability

Please use GitHub's **Report a vulnerability** button on the Security tab of
this repository. Do not open a public issue for security problems.

## Controls in this project

This table lists only controls that the code in this repository implements.

| Area | Control | Where |
|---|---|---|
| Container | Runs as a numeric non-root user (UID 10001); read-only root filesystem; all Linux capabilities dropped; no privilege escalation; RuntimeDefault seccomp profile | `Dockerfile`, `deploy/helm/infra-platform/templates/deployment.yaml` |
| Container | No service account token mounted into the pod | `deployment.yaml` (`automountServiceAccountToken: false`) |
| Supply chain | Image scanned with Trivy in the pipeline; the build fails on fixable HIGH or CRITICAL findings | `ci/Jenkinsfile` |
| Supply chain | ECR tags are immutable, images are scanned on push, and the repository is encrypted with a customer-managed KMS key | `infrastructure/ecr.tf` |
| Infrastructure as code | Checkov scans the Terraform; every accepted finding has a written reason | `infrastructure/.checkov.yaml` |
| Kubernetes API | Public endpoint limited to `cluster_admin_cidrs`; private endpoint on; access entries instead of the aws-auth ConfigMap | `infrastructure/eks.tf` |
| Kubernetes data | Secrets encrypted in etcd with a KMS key that rotates yearly; all control plane log types sent to CloudWatch | `infrastructure/eks.tf` |
| Network | Worker nodes in private subnets with no public IPs; the VPC default security group allows nothing | `infrastructure/modules/networking` |
| CI credentials | The CI server gets a policy that can push to one ECR repository and nothing else | `infrastructure/ecr.tf` (`ci_push` policy) |
| Availability | PodDisruptionBudget keeps at least one pod during node drains; rolling updates with `maxUnavailable: 0`; graceful shutdown on SIGTERM | Helm chart, `app/sample-app/main.py` |

## Known gaps (lab scope)

- No network policies between namespaces.
- No admission policy engine (Kyverno or Gatekeeper) to enforce the pod settings above.
- One NAT gateway, so private-subnet egress depends on one AZ.
- No image signing (cosign) or SBOM publishing yet.
