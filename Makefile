SHELL := /bin/bash

.DEFAULT_GOAL := help

RED    := \033[1;31m
YELLOW := \033[1;33m
GREEN  := \033[1;32m
CYAN   := \033[1;36m
RESET  := \033[0m

# ------------------------------------------------------------------------------
# Global settings
# ------------------------------------------------------------------------------

# TF_ENV selects which environment directory to operate on.
# We default to "dev" because that's your first playground.
TF_ENV ?= dev


# ------------------------------------------------------------------------------
# Help
# ------------------------------------------------------------------------------
.PHONY: help
help: ## Show all available targets with short descriptions.
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make <target> [TF_ENV=dev|staging|prod]\n\nTargets:\n"} /^[a-zA-Z0-9_.-]+:.*##/ { printf "  %-40s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

# -----------------------------------------------------------------------------------
# Cluster setup
# -----------------------------------------------------------------------------------
.PHONY: setup-minikube
setup-minikube: ## Ensure Minikube cluster is running with correct profile.
	@echo -e "$(CYAN) Ensure Minikube cluster is running with correct profile $(RESET)"; \
	$(MAKE) -f Makefile_Setup ensure-minikube; \
	$(MAKE) -f Makefile_Setup enable-minikube-addons; \
	$(MAKE) -f Makefile_Setup check-clusterinfo; \
	$(MAKE) -f Makefile_Setup kubectl-get-nodes

.PHONY: setup-terraform
setup-terraform: ## 
	@printf '$(CYAN) %s $(RESET) \n' \
		' What will we do to setup Terraform: ' \
		' 		- Step 1. Install latest Terraform' \
		' 		- Step 2. Verify Terraform installed'; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _
	$(MAKE) -f Makefile_Setup tf-ensure-installed

.PHONY: login-into-hcp-terraform 
login-into-hcp-terraform: setup-terraform ## Run 'terraform login' to authorize CLI with HCP Terraform.
	@printf '$(CYAN) %s $(RESET) \n' \
		' Login into HCP Terraform using terraform login ' \
		' 	- It will authorize CLI with HCP Terraform ' \
		' 	- Opens a browser or prints a URL to authorize your CLI against HCP Terraform. ' \
		' 	- It will Saves the API token to `~/.terraform.d/credentials.tfrc.json` '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _
	$(MAKE) -f Makefile_HCP_TR tf-login-cloud	

.PHONY: tf-workflow-with-hcp-terraform-as-remote-backend-for-state-init-plan-apply-verify-destroy
tf-workflow-with-hcp-terraform-as-remote-backend-for-state-init-plan-apply-verify-destroy: login-into-hcp-terraform ## Run init, fmt, validate, and plan for the selected environment.
	@printf '$(CYAN)%s$(RESET)\n' \
		'Verifying Terraform workflow with HCP Terraform as the backend for remote state for $(TF_ENV)...' \
		'Step A. Clean Everything (remove previous runs outputs)' ; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _
	$(MAKE) -f Makefile_HCP_TR tf-clean-force


# These commands run from the local workstation. 
# `tf-init` installs Terraform providers and initializes 
# the HCP Terraform backend.
.PHONY : phase-1-prepare-locally
phase-1-prepare-locally: login-into-hcp-terraform
	$(MAKE) -f Makefile_TR_ArgoCD verify-prereqs
	$(MAKE) -f Makefile_TR_ArgoCD make tf-fmt
	$(MAKE) -f Makefile_TR_ArgoCD make tf-init
	$(MAKE) -f Makefile_TR_ArgoCD make tf-validate


# The local Terraform CLI submits the run to HCP Terraform. 
# HCP Terraform assigns the run to the configured Agent pool, 
# and the HCP Terraform Agent executes the Terraform apply.
# The initial bootstrap installs:
# 	- The `argocd` namespace.
# 	- The Argo CD Helm release.
# 	- Argo CD CRDs and control-plane resources.
.PHONY: phase-2-bootstrap-argocd-through-HCP-terraform-agent
phase-2-bootstrap-argocd-through-HCP-terraform-agent:
	$(MAKE) -f Makefile_TR_ArgoCD agent-check
	$(MAKE) -f Makefile_TR_ArgoCD agent-bootstrap

# The root Application must not be applied until 
# the Argo CD `Application` CRD is registered and 
# established in Kubernetes.
.PHONY: phase-3-confirm-application-crd-registered-and-established
phase-3-confirm-application-crd-registered-and-established:
	$(MAKE) -f Makefile_TR_ArgoCD verify-argocd-crd
	$(MAKE) -f Makefile_TR_ArgoCD verify-argocd

# Create the root application
# - The root Application is Terraform-managed. 
#   It points Argo CD to environments/dev/applications
# - Argo CD reads that directory and creates the child 
#   Application manifests found there.
.PHONY: phase-4-create-root-application
phase-4-create-root-application:
	$(MAKE) -f Makefile_TR_ArgoCD agent-apply-root

# Verify GitOps reconciliation
# Expected result:
# 	- The root Application exists in the `argocd` namespace.
# 	- The `hello-app` child Application exists.
# 	- The child Application is `Synced`.
# 	- The child Application is `Healthy`.
# 	- The `hello-app` Deployment is available.
# 	- The `hello-app` Service exists.
.PHONY: phase-5-verify-gitops-reconciliation
phase-5-verify-gitops-reconciliation: 
	$(MAKE) -f Makefile_TR_ArgoCD verify-root
	$(MAKE) -f Makefile_TR_ArgoCD verify-app
	$(MAKE) -f Makefile_TR_ArgoCD verify-all

# Collect Evidence
# - The `evidence` target displays Terraform outputs, Kubernetes node status, 
#   	Argo CD pod status, Application synchronization and health, and application resources.
.PHONY: phase-6-collect-evidence
phase-6-collect-evidence:
	$(MAKE) -f Makefile_TR_ArgoCD tf-output
	$(MAKE) -f Makefile_TR_ArgoCD evidence

.PHONY : execute-all-phases-for-fresh-environment
execute-all-phases-for-fresh-environment: login-into-hcp-terraform
	@printf '$(CYAN) %s $(RESET) \n' \
		' phase-1-prepare-locally '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _
	$(MAKE) phase-1-prepare-locally

	@printf '$(CYAN) %s $(RESET) \n' \
		' phase-2-bootstrap-argocd-through-HCP-terraform-agent '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _	
	$(MAKE) phase-2-bootstrap-argocd-through-HCP-terraform-agent

	@printf '$(CYAN) %s $(RESET) \n' \
		' phase-3-confirm-application-crd-registered-and-established '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _	
	$(MAKE) phase-3-confirm-application-crd-registered-and-established

	@printf '$(CYAN) %s $(RESET) \n' \
		' phase-4-create-root-application '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _	
	$(MAKE) phase-4-create-root-application

	@printf '$(CYAN) %s $(RESET) \n' \
		' phase-5-verify-gitops-reconciliation '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _	
	$(MAKE) phase-5-verify-gitops-reconciliation

	@printf '$(CYAN) %s $(RESET) \n' \
		' phase-6-collect-evidence '; \
	printf '$(CYAN) %s $(RESET) \n' "Press ENTER to continue..."; \
	read -r _	
	$(MAKE) phase-6-collect-evidence

.PHONY: run-this-for-normal-terraform-changes-after-bootstrap
run-this-for-normal-terraform-changes-after-bootstrap:
	$(MAKE) -f Makefile_TR_ArgoCD tf-fmt
	$(MAKE) -f Makefile_TR_ArgoCD tf-validate
	$(MAKE) -f Makefile_TR_ArgoCD agent-run-plan
	$(MAKE) -f Makefile_TR_ArgoCD agent-run-apply
	$(MAKE) -f Makefile_TR_ArgoCD verify-all

.PHONY: run-this-for-normal-applcation-changes
run-this-for-normal-applcation-changes:
	$(MAKE) -f Makefile_TR_ArgoCD verify-root
	$(MAKE) -f Makefile_TR_ArgoCD verify-app









# Example: safe usage pattern
# Start from a clean shell.
# Run:
# bash
# make setup-minikube
# This ensures k8s-learning profile is up and configured.

# Then run:
# bash
# make setup-terraform

