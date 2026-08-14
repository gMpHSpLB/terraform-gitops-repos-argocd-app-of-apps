Yes. We should turn points 8, 9, and 10 into explicit, documented Make targets:

Point 8: Verify Argo CD and the GitOps application.

Point 9: Document and run the HCP Terraform Agent workflow.

Point 10: Verify the portfolio outputs and display the final execution evidence.

The important distinction is that Make targets cannot make HCP Terraform execute locally or remotely. The HCP Terraform workspace controls execution mode. With a CLI-driven Agent workspace, commands such as terraform plan and terraform apply are initiated locally but execute through HCP Terraform on the registered Agent.

1. Recommended flow
Use this sequence:

text
Local workstation
    │
    ├── make tf-fmt
    ├── make tf-init
    ├── make tf-validate
    └── make tf-plan
            │
            ▼
HCP Terraform workspace
    │
    └── HCP Terraform Agent
            │
            └── Minikube Kubernetes API

After Terraform bootstrap:
    │
    ├── make verify-argocd
    ├── make verify-root
    ├── make verify-app
    └── make verify-all
For the initial CRD bootstrap:

text
make tf-bootstrap-argocd
        │
        ├── Creates argocd namespace
        └── Installs Argo CD Helm release

make verify-argocd-crd
        │
        └── Confirms Application CRD exists

make tf-apply-root
        │
        └── Creates Terraform-managed root Application

make verify-all
        │
        ├── Verifies Argo CD
        ├── Verifies root Application
        ├── Verifies child Application
        └── Verifies hello-app workload
The two-stage bootstrap is deliberate. The Kubernetes Application custom resource should not be planned before the Argo CD Application CRD is available.

2. Replace the Makefile
Use the following Makefile as the documented workflow.

makefile
SHELL := /usr/bin/env bash

.DEFAULT_GOAL := help

# --------------------------------------------------------------------
# Project configuration
# --------------------------------------------------------------------

# Terraform configuration directory.
# This directory contains backend.tf, main.tf, variables.tf,
# outputs.tf, and terraform.tfvars.
TF_DIR := platform-infra/environments/dev

# Terraform variable file used by all remote runs.
TFVARS := terraform.tfvars

# Commands can be overridden by the caller:
# make TF=tofu KUBECTL=kubectl ...
TF ?= terraform
KUBECTL ?= kubectl
MINIKUBE ?= minikube
HELM ?= helm

# Kubernetes context used by local verification commands.
KUBE_CONTEXT ?= minikube

# Terraform-managed Argo CD namespace.
ARGOCD_NAMESPACE ?= argocd

# Terraform-managed root Application.
ROOT_APPLICATION ?= root-app-of-apps

# Argo CD-managed child Application.
CHILD_APPLICATION ?= hello-app

# Argo CD-managed application namespace.
APP_NAMESPACE ?= hello-app

# Local port-forward port.
LOCAL_APP_PORT ?= 8080

# --------------------------------------------------------------------
# Help
# --------------------------------------------------------------------

.PHONY: help

help:
	@echo ""
	@echo "TF-03 Terraform + Argo CD + GitOps workflow"
	@echo ""
	@echo "Preparation and formatting:"
	@echo "  make tf-fmt                 Format Terraform configuration"
	@echo "  make tf-init                Initialize providers and HCP Terraform"
	@echo "  make tf-validate            Validate Terraform configuration"
	@echo "  make verify-prereqs         Verify Minikube and local kubectl access"
	@echo ""
	@echo "Terraform bootstrap:"
	@echo "  make tf-plan                Create a normal HCP Terraform plan"
	@echo "  make tf-bootstrap-argocd    Initial targeted apply: namespace + Argo CD"
	@echo "  make verify-argocd-crd      Confirm the Argo CD Application CRD exists"
	@echo "  make tf-apply-root          Apply root Application and remaining resources"
	@echo "  make tf-apply                Apply the complete Terraform configuration"
	@echo ""
	@echo "HCP Terraform Agent workflow:"
	@echo "  make agent-check             Explain and check Agent prerequisites"
	@echo "  make agent-run-plan          Run a plan through HCP Terraform Agent"
	@echo "  make agent-run-apply         Run an apply through HCP Terraform Agent"
	@echo "  make agent-bootstrap         Run initial Argo CD bootstrap through Agent"
	@echo "  make agent-apply-root        Create root Application through Agent"
	@echo ""
	@echo "Argo CD and GitOps verification:"
	@echo "  make verify-argocd           Verify Argo CD namespace, pods, services, CRDs"
	@echo "  make verify-root             Verify root and child Applications"
	@echo "  make verify-app              Verify hello-app namespace and workloads"
	@echo "  make verify-all              Run all verification checks"
	@echo "  make argocd-events            Show Argo CD namespace events"
	@echo "  make argocd-logs              Show recent Argo CD controller logs"
	@echo "  make app-port-forward         Forward hello-app Service to localhost"
	@echo ""
	@echo "Outputs and cleanup:"
	@echo "  make tf-output               Display Terraform outputs"
	@echo "  make evidence                Display portfolio verification evidence"
	@echo "  make tf-destroy              DESTRUCTIVE: destroy TF-03 resources"
	@echo ""

# --------------------------------------------------------------------
# Terraform preparation
# --------------------------------------------------------------------

.PHONY: tf-fmt tf-init tf-validate tf-plan

tf-fmt:
	@echo "==> Formatting Terraform files locally"
	$(TF) -chdir=$(TF_DIR) fmt -recursive

tf-init:
	@echo "==> Initializing Terraform from $(TF_DIR)"
	@echo "    Provider installation is initiated locally."
	@echo "    Remote plan/apply execution is controlled by HCP Terraform."
	$(TF) -chdir=$(TF_DIR) init

tf-validate:
	@echo "==> Validating Terraform configuration locally"
	$(TF) -chdir=$(TF_DIR) validate

tf-plan:
	@echo "==> Starting a normal Terraform plan"
	@echo "    The CLI submits the run to HCP Terraform."
	@echo "    The HCP Terraform Agent executes the remote plan."
	$(TF) -chdir=$(TF_DIR) plan -var-file=$(TFVARS)

# --------------------------------------------------------------------
# Initial Terraform bootstrap
# --------------------------------------------------------------------

.PHONY: tf-bootstrap-argocd verify-argocd-crd tf-apply-root tf-apply

tf-bootstrap-argocd:
	@echo "==> Initial Argo CD bootstrap"
	@echo "    This is a one-time targeted apply."
	@echo "    It installs the Terraform-managed Argo CD platform."
	@echo "    It does not create the root Application yet."
	@echo ""
	@echo "    Expected remote resources:"
	@echo "      - Namespace: $(ARGOCD_NAMESPACE)"
	@echo "      - Helm release: argocd"
	@echo ""
	$(TF) -chdir=$(TF_DIR) apply \
		-target=helm_release.argocd \
		-var-file=$(TFVARS)

verify-argocd-crd:
	@echo "==> Waiting for the Argo CD Application CRD"
	$(KUBECTL) \
		--context=$(KUBE_CONTEXT) \
		wait \
		--for=condition=Established \
		crd/applications.argoproj.io \
		--timeout=120s
	@echo ""
	@echo "==> Argo CD Application CRD is available"
	$(KUBECTL) \
		--context=$(KUBE_CONTEXT) \
		get crd applications.argoproj.io

tf-apply-root:
	@echo "==> Creating the Terraform-managed root Application"
	@echo "    The Argo CD Application CRD must already exist."
	@echo "    The root Application will point Argo CD to the GitOps repository."
	$(TF) -chdir=$(TF_DIR) apply -var-file=$(TFVARS)

tf-apply:
	@echo "==> Starting a normal Terraform apply"
	@echo "    The HCP Terraform Agent executes the apply."
	$(TF) -chdir=$(TF_DIR) apply -var-file=$(TFVARS)

# --------------------------------------------------------------------
# Stage 1: Local prerequisite verification
# --------------------------------------------------------------------

.PHONY: verify-prereqs verify-context verify-api verify-node

verify-prereqs: verify-context verify-api verify-node
	@echo ""
	@echo "==> Local prerequisite verification completed"
	@echo "    Note: this verifies local kubectl access."
	@echo "    It does not replace the Agent-container connectivity test."

verify-context:
	@echo "==> Checking current Kubernetes context"
	@echo "Expected context: $(KUBE_CONTEXT)"
	@current_context=$$($(KUBECTL) config current-context); \
	if [ "$$current_context" != "$(KUBE_CONTEXT)" ]; then \
		echo "ERROR: Current context is '$$current_context'"; \
		echo "Run: kubectl config use-context $(KUBE_CONTEXT)"; \
		exit 1; \
	fi
	@echo "OK: current context is $(KUBE_CONTEXT)"

verify-api:
	@echo "==> Checking Kubernetes API availability"
	$(KUBECTL) \
		--context=$(KUBE_CONTEXT) \
		version --output=yaml

verify-node:
	@echo "==> Checking Kubernetes node readiness"
	$(KUBECTL) \
		--context=$(KUBE_CONTEXT) \
		get nodes

# --------------------------------------------------------------------
# Stage 2: HCP Terraform Agent workflow
# --------------------------------------------------------------------

.PHONY: agent-check agent-run-plan agent-run-apply agent-bootstrap agent-apply-root

agent-check:
	@echo "==> HCP Terraform Agent checklist"
	@echo ""
	@echo "1. The HCP Terraform workspace must use Agent execution mode."
	@echo "2. The workspace must use the intended Agent pool."
	@echo "3. The Agent must be registered and waiting for jobs."
	@echo "4. The Agent container must mount the kubeconfig at:"
	@echo "   /home/tfc-agent/.kube/config"
	@echo "5. The kubeconfig must contain embedded certificate data or"
	@echo "   valid certificate paths inside the Agent container."
	@echo "6. The Kubernetes API endpoint must be reachable from the Agent."
	@echo ""
	@echo "Local Agent container status:"
	@docker ps --filter "name=hcp-agent-minikube" \
		--format 'table {{.Names}}\t{{.Status}}\t{{.Image}}' || true
	@echo ""
	@echo "Use this command to follow Agent logs:"
	@echo "  docker logs -f hcp-agent-minikube"

agent-run-plan:
	@echo "==> Starting a plan through HCP Terraform"
	@echo "    Local action: Terraform CLI submits the run."
	@echo "    Remote action: HCP Terraform Agent executes the plan."
	$(TF) -chdir=$(TF_DIR) plan -var-file=$(TFVARS)

agent-run-apply:
	@echo "==> Starting an apply through HCP Terraform"
	@echo "    Local action: Terraform CLI submits the run."
	@echo "    Remote action: HCP Terraform Agent executes the apply."
	$(TF) -chdir=$(TF_DIR) apply -var-file=$(TFVARS)

agent-bootstrap:
	@echo "==> Starting initial Argo CD bootstrap through HCP Terraform Agent"
	@echo "    This performs the one-time targeted apply."
	$(TF) -chdir=$(TF_DIR) apply \
		-target=helm_release.argocd \
		-var-file=$(TFVARS)

agent-apply-root:
	@echo "==> Creating root Application through HCP Terraform Agent"
	@echo "    The Application CRD must already be established."
	$(TF) -chdir=$(TF_DIR) apply -var-file=$(TFVARS)

# --------------------------------------------------------------------
# Stage 3: Argo CD and application verification
# --------------------------------------------------------------------

.PHONY: verify-argocd verify-root verify-app verify-all

verify-argocd:
	@echo "==> Verifying Terraform-managed Argo CD platform"
	@echo ""
	@echo "-- Namespace --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get namespace $(ARGOCD_NAMESPACE)
	@echo ""
	@echo "-- Pods --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get pods -n $(ARGOCD_NAMESPACE)
	@echo ""
	@echo "-- Services --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get svc -n $(ARGOCD_NAMESPACE)
	@echo ""
	@echo "-- Application CRD --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get crd applications.argoproj.io
	@echo ""
	@echo "==> Argo CD platform verification completed"

verify-root:
	@echo "==> Verifying root and child Argo CD Applications"
	@echo ""
	@echo "-- Applications --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get applications -n $(ARGOCD_NAMESPACE)
	@echo ""
	@echo "-- Root Application details --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		describe application $(ROOT_APPLICATION) \
		-n $(ARGOCD_NAMESPACE)
	@echo ""
	@echo "-- Child Application details --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		describe application $(CHILD_APPLICATION) \
		-n $(ARGOCD_NAMESPACE)

verify-app:
	@echo "==> Verifying Argo CD-managed hello application"
	@echo ""
	@echo "-- Namespace --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get namespace $(APP_NAMESPACE)
	@echo ""
	@echo "-- Workloads and Service --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get all -n $(APP_NAMESPACE)
	@echo ""
	@echo "-- Deployment rollout --"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		rollout status deployment/$(CHILD_APPLICATION) \
		-n $(APP_NAMESPACE) \
		--timeout=120s

verify-all: verify-argocd verify-root verify-app
	@echo ""
	@echo "==> TF-03 verification completed"
	@echo "Expected final state:"
	@echo "  - Argo CD pods are Ready"
	@echo "  - Root Application exists"
	@echo "  - Child Application exists"
	@echo "  - Child Application is Synced and Healthy"
	@echo "  - hello-app Deployment is available"
	@echo "  - hello-app Service exists"

# --------------------------------------------------------------------
# Argo CD status and troubleshooting
# --------------------------------------------------------------------

.PHONY: argocd-status argocd-events argocd-logs app-status

argocd-status:
	@echo "==> Argo CD Application status"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get applications -n $(ARGOCD_NAMESPACE) \
		-o custom-columns=\
NAME:.metadata.name,\
SYNC:.status.sync.status,\
HEALTH:.status.health.status,\
MESSAGE:.status.operationState.message

argocd-events:
	@echo "==> Recent events in the Argo CD namespace"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get events -n $(ARGOCD_NAMESPACE) \
		--sort-by=.lastTimestamp

argocd-logs:
	@echo "==> Recent Argo CD controller logs"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		logs -n $(ARGOCD_NAMESPACE) \
		-l app.kubernetes.io/name=argocd-application-controller \
		--all-containers=true \
		--tail=100

app-status:
	@echo "==> hello-app resources"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get all -n $(APP_NAMESPACE)
	@echo ""
	@echo "==> hello-app Application status"
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		get application $(CHILD_APPLICATION) \
		-n $(ARGOCD_NAMESPACE) \
		-o custom-columns=\
NAME:.metadata.name,\
SYNC:.status.sync.status,\
HEALTH:.status.health.status,\
REVISION:.status.sync.revision

# --------------------------------------------------------------------
# Application access
# --------------------------------------------------------------------

.PHONY: app-port-forward

app-port-forward:
	@echo "==> Forwarding hello-app Service"
	@echo "Open another terminal and run:"
	@echo "  curl http://127.0.0.1:$(LOCAL_APP_PORT)"
	@echo ""
	$(KUBECTL) --context=$(KUBE_CONTEXT) \
		port-forward \
		-n $(APP_NAMESPACE) \
		service/$(CHILD_APPLICATION) \
		$(LOCAL_APP_PORT):80

# --------------------------------------------------------------------
# Outputs and portfolio evidence
# --------------------------------------------------------------------

.PHONY: tf-output evidence

tf-output:
	@echo "==> Terraform outputs"
	$(TF) -chdir=$(TF_DIR) output

evidence:
	@echo "============================================================"
	@echo "TF-03 PORTFOLIO VERIFICATION EVIDENCE"
	@echo "============================================================"
	@echo ""
	@echo "Terraform/HCP Terraform outputs:"
	$(TF) -chdir=$(TF_DIR) output || true
	@echo ""
	@echo "Kubernetes nodes:"
	$(KUBECTL) --context=$(KUBE_CONTEXT) get nodes
	@echo ""
	@echo "Argo CD pods:"
	$(KUBECTL) --context=$(KUBE_CONTEXT) get pods -n $(ARGOCD_NAMESPACE)
	@echo ""
	@echo "Argo CD Applications:"
	$(KUBECTL) --context=$(KUBE_CONTEXT) get applications \
		-n $(ARGOCD_NAMESPACE) \
		-o custom-columns=\
NAME:.metadata.name,\
SYNC:.status.sync.status,\
HEALTH:.status.health.status
	@echo ""
	@echo "Application resources:"
	$(KUBECTL) --context=$(KUBE_CONTEXT) get all -n $(APP_NAMESPACE)
	@echo ""
	@echo "============================================================"

# --------------------------------------------------------------------
# Destructive operations
# --------------------------------------------------------------------

.PHONY: tf-destroy

tf-destroy:
	@echo "WARNING: This destroys the TF-03 Terraform-managed resources."
	@echo "This may remove Argo CD and the Terraform-managed root Application."
	@read -r -p "Type DESTROY to continue: " confirmation; \
	if [ "$$confirmation" = "DESTROY" ]; then \
		$(TF) -chdir=$(TF_DIR) destroy -var-file=$(TFVARS); \
	else \
		echo "Destroy cancelled."; \
		exit 1; \
	fi
3. Target mapping to points 8, 9, and 10
Point 8: Verify Argo CD and application
Use:

bash
make verify-argocd
make verify-root
make verify-app
Or run everything:

bash
make verify-all
Use the more focused targets when troubleshooting:

bash
make argocd-status
make app-status
make argocd-events
make argocd-logs
Argo CD reports both synchronization and health. Sync status indicates whether live resources match the desired state, while health indicates whether resources are functioning correctly.

Point 9: Run through HCP Terraform Agent
Use:

bash
make agent-check
make agent-run-plan
make agent-run-apply
For the first installation:

bash
make agent-bootstrap
make verify-argocd-crd
make agent-apply-root
The local terminal starts and watches the run, but the plan or apply is executed through HCP Terraform and the Agent. HCP Terraform’s CLI-driven workflow supports starting and watching remote runs using normal terraform plan and terraform apply commands.

Point 10: Verify outputs and evidence
Use:

bash
make tf-output
make evidence
The evidence target produces a readable terminal snapshot that can be copied into TF-03.md or used for screenshots.

4. Document the workflow in README
Add this section to README.md:

text
## Make-driven execution flow

The Makefile separates local preparation, remote Terraform execution, and Kubernetes verification.

### Phase 1: Prepare locally

```bash
make verify-prereqs
make tf-fmt
make tf-init
make tf-validate
```

These commands run from the local workstation. `tf-init` installs Terraform providers and initializes the HCP Terraform backend.

### Phase 2: Bootstrap Argo CD through the HCP Terraform Agent

```bash
make agent-check
make agent-bootstrap
```

The local Terraform CLI submits the run to HCP Terraform. HCP Terraform assigns the run to the configured Agent pool, and the HCP Terraform Agent executes the Terraform apply.

The initial bootstrap installs:

- The `argocd` namespace.
- The Argo CD Helm release.
- Argo CD CRDs and control-plane resources.

This is a targeted apply used only to solve the Application CRD bootstrap dependency.

### Phase 3: Confirm the Application CRD

```bash
make verify-argocd-crd
make verify-argocd
```

The root Application must not be applied until the Argo CD `Application` CRD is registered and established in Kubernetes.

### Phase 4: Create the root Application

```bash
make agent-apply-root
```

The root Application is Terraform-managed. It points Argo CD to:

```text
environments/dev/applications
```

Argo CD reads that directory and creates the child Application manifests found there.

### Phase 5: Verify GitOps reconciliation

```bash
make verify-root
make verify-app
make verify-all
```

Expected result:

- The root Application exists in the `argocd` namespace.
- The `hello-app` child Application exists.
- The child Application is `Synced`.
- The child Application is `Healthy`.
- The `hello-app` Deployment is available.
- The `hello-app` Service exists.

### Phase 6: Collect evidence

```bash
make tf-output
make evidence
```

The `evidence` target displays Terraform outputs, Kubernetes node status, Argo CD pod status, Application synchronization and health, and application resources.

### Normal application change

After bootstrap, application changes are made in the GitOps repository:

```bash
cd ../tf03-gitops-repo

# Edit application manifests.

git add .
git commit -m "Update hello application"
git push origin main
```

Argo CD detects the Git change and reconciles the application. Terraform does not need to be run for normal application changes.

### Troubleshooting

```bash
make argocd-status
make app-status
make argocd-events
make argocd-logs
```

These targets help distinguish:

- Terraform or HCP Agent failures.
- Argo CD repository synchronization failures.
- Kubernetes Deployment or Pod failures.
- Service and application health issues.
5. Recommended command sequence
For a fresh TF-03 environment:

bash
make verify-prereqs
make tf-fmt
make tf-init
make tf-validate

make agent-check
make agent-bootstrap

make verify-argocd-crd
make verify-argocd

make agent-apply-root

make verify-root
make verify-app
make verify-all

make tf-output
make evidence
For normal Terraform changes after bootstrap:

bash
make tf-fmt
make tf-validate
make agent-run-plan
make agent-run-apply
make verify-all
For normal application changes:

bash
cd ../tf03-gitops-repo
git add .
git commit -m "Update hello application"
git push origin main

cd ../tf03-terraform-argocd-gitops
make verify-root
make verify-app
This gives future readers a clear operational story: prepare locally, execute infrastructure remotely through the Agent, verify Kubernetes locally, and make application changes through Git.