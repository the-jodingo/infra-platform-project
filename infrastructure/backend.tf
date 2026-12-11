# Remote state in S3 with native state locking (Terraform 1.10+).
# Settings come from backend.hcl:  terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {}
}
