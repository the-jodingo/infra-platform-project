# infra-platform: run `make help`

.PHONY: help setup run test lint image compose-up compose-down kind-up kind-down tf-check tf-plan helm-check check clean

help: ## List targets
	@grep -E '^[a-z-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-13s %s\n", $$1, $$2}'

setup: ## Create .venv with pytest and flake8
	@bash scripts/setup.sh

run: ## Run the service on http://localhost:8080
	python3 app/sample-app/main.py

test: ## Unit tests
	python3 -m pytest -v

lint: ## flake8
	python3 -m flake8 app/ tests/ --max-line-length=120

image: ## Build the container image
	docker build -t infra-platform:dev .

compose-up: ## App + Prometheus + Grafana on your laptop
	docker compose up --build -d

compose-down: ## Stop the compose stack
	docker compose down

kind-up: ## Local Kubernetes: kind cluster + Helm chart (add MONITORING=1 for Prometheus/Grafana)
	bash scripts/deploy-kind.sh $(if $(MONITORING),--monitoring,)

kind-down: ## Delete the kind cluster
	kind delete cluster --name infra-platform

tf-check: ## Terraform fmt, validate, and Checkov (no AWS credentials needed)
	terraform -chdir=infrastructure fmt -check -recursive
	terraform -chdir=infrastructure init -backend=false -input=false >/dev/null
	terraform -chdir=infrastructure validate
	checkov -d infrastructure --framework terraform --config-file infrastructure/.checkov.yaml --compact --quiet

tf-plan: ## Plan against AWS (needs infrastructure/backend.hcl and terraform.tfvars)
	terraform -chdir=infrastructure init -backend-config=backend.hcl
	terraform -chdir=infrastructure plan -out=tfplan

helm-check: ## Lint the chart and check what it renders (needs helm and kubeconform)
	@set -e; for env in kind eks; do \
	  helm lint deploy/helm/infra-platform -f deploy/helm/infra-platform/values-$$env.yaml --strict --quiet; \
	  helm template infra-platform deploy/helm/infra-platform -n infra-platform -f deploy/helm/infra-platform/values-$$env.yaml \
	    | kubeconform -strict -summary -schema-location default \
	        -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'; \
	done

check: lint test tf-check helm-check ## Every local check

clean: ## Remove caches
	find . -type d -name __pycache__ -prune -exec rm -rf {} +
	rm -rf .pytest_cache
