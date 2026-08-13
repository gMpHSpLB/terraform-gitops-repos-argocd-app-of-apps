TF-03 implementation plan
TF-03 should create a single handoff between Terraform and Argo CD:

text
Terraform
  ├── Creates argocd namespace
  ├── Installs Argo CD Helm chart
  └── Creates one root Argo CD Application
          │
          ▼
       Git repository
          │
          └── Child Application manifests
                  │
                  ▼
              Application workloads
Terraform will manage the Argo CD platform and bootstrap object. Argo CD will manage application namespaces, Deployments, Services, and other application resources. Argo CD’s documented model is to continuously compare Git-defined desired state with the Kubernetes cluster’s live state.

The most important correction to the supplied design is this: for the first version, use a simple hello-world child Application, not the monitoring example with multi-source Helm values. That keeps the GitOps flow understandable and avoids introducing Prometheus, external Helm repositories, values files, and additional troubleshooting at the same time.

1. Recommended architecture
Use this ownership model:

Object	Owner
argocd namespace	Terraform
Argo CD Helm release	Terraform
Argo CD CRDs and control-plane resources	Helm release managed by Terraform
Root Application	Terraform
Child Applications	Argo CD, from Git
Application namespace	Argo CD
Application Deployment	Argo CD
Application Service	Argo CD
Application ConfigMaps	Argo CD
Do not create the hello application namespace, Deployment, or Service with Terraform. They should exist only in the GitOps repository.

Why app-of-apps?
The root Application points to a directory containing child Application manifests:

text
root Application
       │
       ▼
environments/dev/applications/
       │
       └── hello-app.yaml
                    │
                    ▼
              apps/hello-app/
                    │
                    ├── namespace.yaml
                    ├── deployment.yaml
                    └── service.yaml
The root Application is Terraform-managed only because something must perform the initial handoff. After that, adding or changing applications should be a Git commit followed by Argo CD reconciliation, not a Terraform apply.

2. Important corrections
Chart version
The supplied 10.3.3 value is an Argo CD Helm chart version, not the Argo CD application version. The chart release information associates chart 10.3.3 with Argo CD v3.5.1.

Pinning the version is good for a portfolio project, but verify that the chart is compatible with your Kubernetes version before applying. Do not use an unbounded chart version such as >= 10.3.3.

wait = true
wait = true tells the Helm provider to wait for resources to become ready before considering the Helm release successful. The provider documentation describes this readiness behavior for helm_release.

It is useful here because the next Terraform resource needs the Argo CD Application CRD. However, wait = true is not a universal guarantee that Terraform’s Kubernetes provider can plan a CRD-backed resource in the same operation.

kubernetes_manifest limitation
kubernetes_manifest is strongly typed against the Kubernetes API. On a fresh plan, the Application CRD may not exist yet, so Terraform can fail before Helm has installed it.

Therefore, use this practical approach:

Plan and apply the Argo CD Helm release first.

Confirm the applications.argoproj.io CRD exists.

Run a normal plan and apply to create the root Application.

This is the clearest approach for learning and interviews. It also avoids adding a third provider before you understand the basic flow.

The alekc/kubectl provider can avoid some CRD plan-time validation issues, but it introduces another provider and weaker Terraform schema validation. We can add it later if you specifically want a one-pass bootstrap.

3. Repository layout
Create a new TF-03 repository or directory like this:

text
tf03-terraform-argocd-gitops/
├── README.md
├── Makefile
└── platform-infra/
    └── environments/
        └── dev/
            ├── backend.tf
            ├── main.tf
            ├── variables.tf
            ├── outputs.tf
            └── terraform.tfvars

gitops-repo/
├── apps/
│   └── hello-app/
│       ├── namespace.yaml
│       ├── deployment.yaml
│       └── service.yaml
└── environments/
    └── dev/
        └── applications/
            └── hello-app.yaml
For the first implementation, keep the Terraform root module self-contained. Do not use:

text
source = "../../modules/argocd-bootstrap"
unless that module is inside the uploaded Terraform working directory. In an HCP Terraform CLI-driven remote run, Terraform uploads the selected configuration directory, not an arbitrary directory elsewhere on your local filesystem.

4. GitOps repository files
Replace the placeholder repository URL in the child Application and Terraform variables.

Assume the GitOps repository is:

text
https://github.com/YOUR_GITHUB_USERNAME/tf03-gitops-repo.git
apps/hello-app/namespace.yaml
text
apiVersion: v1
kind: Namespace
metadata:
  name: hello-app
  labels:
    app.kubernetes.io/part-of: tf03-gitops
    app.kubernetes.io/managed-by: argocd
apps/hello-app/deployment.yaml
text
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello-app
  namespace: hello-app
  labels:
    app.kubernetes.io/name: hello-app
    app.kubernetes.io/part-of: tf03-gitops
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: hello-app
  template:
    metadata:
      labels:
        app.kubernetes.io/name: hello-app
        app.kubernetes.io/part-of: tf03-gitops
    spec:
      containers:
        - name: hello-app
          image: hashicorp/http-echo:1.0.0
          args:
            - "-text=hello from Terraform and Argo CD"
          ports:
            - name: http
              containerPort: 5678
              protocol: TCP
          readinessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 2
            periodSeconds: 5
          livenessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 5
            periodSeconds: 10
          resources:
            requests:
              cpu: 10m
              memory: 16Mi
            limits:
              cpu: 100m
              memory: 64Mi
apps/hello-app/service.yaml
text
apiVersion: v1
kind: Service
metadata:
  name: hello-app
  namespace: hello-app
  labels:
    app.kubernetes.io/name: hello-app
    app.kubernetes.io/part-of: tf03-gitops
spec:
  type: ClusterIP
  selector:
    app.kubernetes.io/name: hello-app
  ports:
    - name: http
      port: 80
      targetPort: http
      protocol: TCP
environments/dev/applications/hello-app.yaml
This is the child Application. Argo CD will create it when the root Application synchronizes the directory.

text
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: hello-app
  namespace: argocd
  labels:
    app.kubernetes.io/part-of: tf03-gitops
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  source:
    repoURL: https://github.com/YOUR_GITHUB_USERNAME/tf03-gitops-repo.git
    targetRevision: main
    path: apps/hello-app
  destination:
    server: https://kubernetes.default.svc
    namespace: hello-app
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
The CreateNamespace=true option makes Argo CD create the destination namespace if it does not already exist. Since namespace.yaml is also in the application directory, you can choose one owner. For a clean ownership model, I recommend this adjustment:

Keep namespace.yaml in Git.

Remove CreateNamespace=true.

Let the child Application manage the namespace through Git.

Use this final child Application:

text
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: hello-app
  namespace: argocd
  labels:
    app.kubernetes.io/part-of: tf03-gitops
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  source:
    repoURL: https://github.com/YOUR_GITHUB_USERNAME/tf03-gitops-repo.git
    targetRevision: main
    path: apps/hello-app
  destination:
    server: https://kubernetes.default.svc
    namespace: hello-app
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
Commit and push these files before continuing:

bash
cd ~/path/to/tf03-gitops-repo

git add .
git commit -m "Add hello app for TF-03 app-of-apps"
git push origin main
5. Terraform files
Create:

text
platform-infra/environments/dev/
backend.tf
Use a new workspace for TF-03:

text
terraform {
  required_version = ">= 1.15.0"

  cloud {
    organization = "hcrmapp-platform-lab"

    workspaces {
      name = "tf03-argocd-gitops-dev-hcp-agent"
    }
  }
}
Create this workspace in HCP Terraform before running Terraform:

text
tf03-argocd-gitops-dev-hcp-agent
Configure it with:

text
Execution mode: Agent
Agent pool: hcp-agent-minikube-wsl-pool
main.tf
text
terraform {
  required_version = ">= 1.15.0"

  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }

    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.38"
    }
  }
}

provider "kubernetes" {
  config_path    = var.kubeconfig_path
  config_context = var.kube_context
}

provider "helm" {
  kubernetes {
    config_path    = var.kubeconfig_path
    config_context = var.kube_context
  }
}

resource "kubernetes_namespace" "argocd" {
  metadata {
    name = var.argocd_namespace

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "tf-project"                   = "tf03"
    }
  }
}

resource "helm_release" "argocd" {
  name       = "argocd"
  namespace  = kubernetes_namespace.argocd.metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version

  create_namespace = false

  values = [
    yamlencode({
      global = {
        domain = "argocd.${var.environment}.internal"
      }

      configs = {
        params = {
          "server.insecure" = true
        }
      }

      redis-ha = {
        enabled = false
      }

      controller = {
        replicas = 1
      }

      server = {
        replicas = 1
      }

      repoServer = {
        replicas = 1
      }

      applicationSet = {
        replicas = 1
      }

      notifications = {
        enabled = false
      }

      dex = {
        enabled = false
      }

      "ha.enabled" = false
    })
  ]

  wait          = true
  wait_for_jobs = true
  timeout       = 600

  depends_on = [
    kubernetes_namespace.argocd
  ]
}

resource "kubernetes_manifest" "root_application" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"

    metadata = {
      name      = var.root_application_name
      namespace = kubernetes_namespace.argocd.metadata[0].name

      finalizers = [
        "resources-finalizer.argocd.argoproj.io"
      ]

      labels = {
        "app.kubernetes.io/managed-by" = "terraform"
        "tf-project"                   = "tf03"
      }
    }

    spec = {
      project = "default"

      source = {
        repoURL        = var.gitops_repo_url
        targetRevision = var.gitops_repo_revision
        path           = var.gitops_applications_path
      }

      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = kubernetes_namespace.argocd.metadata[0].name
      }

      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
      }
    }
  }

  depends_on = [
    helm_release.argocd
  ]
}
Why use an absolute kubeconfig path?
The HCP Agent container is started with:

bash
-e KUBECONFIG=/home/tfc-agent/.kube/config
-v "$HOME/tfc-agent-kube:/home/tfc-agent/.kube:ro"
The Terraform process inside that container should therefore read:

text
/home/tfc-agent/.kube/config
Do not rely on ~/.kube/config in the Terraform configuration. Tilde expansion depends on the process and shell; Terraform provider configuration should use an explicit path.

variables.tf
text
variable "environment" {
  type        = string
  description = "Deployment environment name."
  default     = "dev"
}

variable "kubeconfig_path" {
  type        = string
  description = "Kubeconfig path visible from the HCP Terraform Agent container."
  default     = "/home/tfc-agent/.kube/config"
}

variable "kube_context" {
  type        = string
  description = "Kubernetes context used by Terraform providers."
  default     = "minikube"
}

variable "argocd_namespace" {
  type        = string
  description = "Namespace where Argo CD is installed."
  default     = "argocd"
}

variable "argocd_chart_version" {
  type        = string
  description = "Pinned Argo CD Helm chart version."
  default     = "10.3.3"
}

variable "gitops_repo_url" {
  type        = string
  description = "Git URL containing the app-of-apps child Application manifests."
}

variable "gitops_repo_revision" {
  type        = string
  description = "Git branch, tag, or commit used by Argo CD."
  default     = "main"
}

variable "gitops_applications_path" {
  type        = string
  description = "Directory containing child Argo CD Application manifests."
  default     = "environments/dev/applications"
}

variable "root_application_name" {
  type        = string
  description = "Name of the Terraform-created root Application."
  default     = "root-app-of-apps"
}
terraform.tfvars
text
environment              = "dev"
kubeconfig_path          = "/home/tfc-agent/.kube/config"
kube_context             = "minikube"
argocd_namespace         = "argocd"
argocd_chart_version     = "10.3.3"
gitops_repo_url          = "https://github.com/YOUR_GITHUB_USERNAME/tf03-gitops-repo.git"
gitops_repo_revision     = "main"
gitops_applications_path = "environments/dev/applications"
root_application_name    = "root-app-of-apps"
Do not commit credentials or private repository tokens. This design assumes the GitOps repository is public. A private repository requires Argo CD repository credentials, which should be a later enhancement.

outputs.tf
text
output "argocd_namespace" {
  description = "Namespace containing the Argo CD installation."
  value       = kubernetes_namespace.argocd.metadata[0].name
}

output "argocd_release_name" {
  description = "Helm release name for Argo CD."
  value       = helm_release.argocd.name
}

output "argocd_chart_version" {
  description = "Installed Argo CD chart version."
  value       = helm_release.argocd.version
}

output "root_application_name" {
  description = "Terraform-created root Argo CD Application."
  value       = var.root_application_name
}

output "gitops_repository" {
  description = "Git repository watched by the root Application."
  value       = var.gitops_repo_url
}

output "gitops_applications_path" {
  description = "Path containing child Application manifests."
  value       = var.gitops_applications_path
}
No sensitive output is required for this first version.

6. The CRD bootstrap sequence
Do not begin with a full terraform plan if the cluster does not already contain the Argo CD CRD. Use this sequence.

Stage A: format and initialize
Run locally from the Terraform root:

bash
cd ~/tf-learning/tf03-terraform-argocd-gitops/platform-infra/environments/dev

terraform fmt -recursive
terraform init
terraform init runs locally and downloads provider plugins. It does not execute the HCP Terraform apply.

Stage B: validate configuration
bash
terraform validate
This checks Terraform syntax and configuration structure. It does not prove that the HCP Agent can access Minikube.

Stage C: install only Argo CD
Because the root Application depends on a CRD that does not yet exist, perform the first bootstrap apply with a target:

bash
terraform apply \
  -target=helm_release.argocd \
  -var-file=terraform.tfvars
Terraform may also include the namespace because the Helm release depends on it.

The -target option is intentionally used only for this initial bootstrap. It is not a normal day-to-day workflow because targeted plans can omit unrelated changes.

Stage D: validate the CRD
Run locally:

bash
kubectl config use-context minikube

kubectl get crd applications.argoproj.io

kubectl wait \
  --for=condition=Established \
  crd/applications.argoproj.io \
  --timeout=120s

kubectl get pods -n argocd
You should see the CRD and Argo CD pods.

Stage E: create the root Application
Now run a normal plan:

bash
terraform plan -var-file=terraform.tfvars
Then:

bash
terraform apply -var-file=terraform.tfvars
At this point, kubernetes_manifest.root_application can validate against the installed CRD.

7. Makefile
Place this Makefile in the TF-03 repository root:

makefile
SHELL := /usr/bin/env bash

TF_DIR := platform-infra/environments/dev
TFVARS := $(TF_DIR)/terraform.tfvars

TF ?= terraform
KUBECTL ?= kubectl
CONTEXT ?= minikube

.PHONY: help tf-fmt tf-init tf-validate tf-plan tf-apply tf-bootstrap-argocd \
        tf-apply-root verify-prereqs verify-argocd verify-root verify-app \
        logs-argocd tf-output tf-destroy

help:
	@echo "Available targets:"
	@echo "  tf-fmt              Format Terraform files"
	@echo "  tf-init             Initialize Terraform and HCP Terraform"
	@echo "  tf-validate         Validate Terraform configuration"
	@echo "  tf-plan             Create a normal Terraform plan"
	@echo "  tf-bootstrap-argocd Install only the Argo CD Helm release"
	@echo "  tf-apply-root       Create the Terraform-managed root Application"
	@echo "  tf-apply             Apply the complete configuration"
	@echo "  verify-prereqs      Verify Minikube and Kubernetes access"
	@echo "  verify-argocd       Verify Argo CD resources"
	@echo "  verify-root         Verify the root and child Applications"
	@echo "  verify-app          Verify hello-app resources"
	@echo "  tf-output           Display Terraform outputs"
	@echo "  tf-destroy          DESTROY the TF-03 resources"

tf-fmt:
	$(TF) -chdir=$(TF_DIR) fmt -recursive

tf-init:
	$(TF) -chdir=$(TF_DIR) init

tf-validate:
	$(TF) -chdir=$(TF_DIR) validate

tf-plan:
	$(TF) -chdir=$(TF_DIR) plan -var-file=terraform.tfvars

tf-bootstrap-argocd:
	$(TF) -chdir=$(TF_DIR) apply \
		-target=helm_release.argocd \
		-var-file=terraform.tfvars

tf-apply-root:
	$(TF) -chdir=$(TF_DIR) apply -var-file=terraform.tfvars

tf-apply:
	$(TF) -chdir=$(TF_DIR) apply -var-file=terraform.tfvars

verify-prereqs:
	@echo "Checking Minikube status..."
	minikube status
	@echo "Checking Kubernetes context..."
	$(KUBECTL) config current-context
	@echo "Checking Kubernetes API..."
	$(KUBECTL) --context=$(CONTEXT) version --output=yaml
	@echo "Checking node readiness..."
	$(KUBECTL) --context=$(CONTEXT) get nodes

verify-argocd:
	$(KUBECTL) --context=$(CONTEXT) get namespace argocd
	$(KUBECTL) --context=$(CONTEXT) get pods -n argocd
	$(KUBECTL) --context=$(CONTEXT) get svc -n argocd
	$(KUBECTL) --context=$(CONTEXT) get crd applications.argoproj.io

verify-root:
	$(KUBECTL) --context=$(CONTEXT) get applications -n argocd
	$(KUBECTL) --context=$(CONTEXT) describe application \
		root-app-of-apps -n argocd

verify-app:
	$(KUBECTL) --context=$(CONTEXT) get all -n hello-app
	$(KUBECTL) --context=$(CONTEXT) get namespace hello-app
	$(KUBECTL) --context=$(CONTEXT) describe application \
		hello-app -n argocd

logs-argocd:
	$(KUBECTL) --context=$(CONTEXT) logs \
		-n argocd \
		-l app.kubernetes.io/name=argocd-server \
		--all-containers=true \
		--tail=100

tf-output:
	$(TF) -chdir=$(TF_DIR) output

tf-destroy:
	@echo "WARNING: This destroys the TF-03 Terraform-managed resources."
	@read -r -p "Type DESTROY to continue: " confirmation; \
	if [ "$$confirmation" = "DESTROY" ]; then \
		$(TF) -chdir=$(TF_DIR) destroy -var-file=terraform.tfvars; \
	else \
		echo "Destroy cancelled."; \
		exit 1; \
	fi
The Makefile target tf-bootstrap-argocd is the only intentionally targeted operation. Use it once during initial setup, then use tf-apply for normal Terraform changes.

8. HCP Agent validation
The HCP Agent must be able to resolve the kubeconfig and every referenced certificate file.

First inspect your kubeconfig:

bash
grep -E 'server:|certificate-authority|client-certificate|client-key|certificate-authority-data|client-certificate-data|client-key-data' \
  "$HOME/tfc-agent-kube/config"
If it contains paths such as:

text
certificate-authority: /home/USER/.minikube/ca.crt
client-certificate: /home/USER/.minikube/profiles/minikube/client.crt
client-key: /home/USER/.minikube/profiles/minikube/client.key
the agent container cannot read them unless those paths are mounted at the same path inside the container.

Preferred approach: embedded kubeconfig
Create a copy with certificate data embedded:

bash
kubectl config view \
  --raw \
  --flatten \
  --minify \
  --context=minikube \
  > "$HOME/tfc-agent-kube/config"
Then inspect it:

bash
grep -E 'certificate-authority:|client-certificate:|client-key:' \
  "$HOME/tfc-agent-kube/config" || true

grep -E 'certificate-authority-data:|client-certificate-data:|client-key-data:' \
  "$HOME/tfc-agent-kube/config"
The first command should produce no file-path entries, while the second should show embedded data fields.

Set secure permissions:

bash
chmod 600 "$HOME/tfc-agent-kube/config"
This avoids mounting the entire .minikube directory into the agent container.

Important API server address issue
Your host-side kubeconfig may contain:

text
server: https://127.0.0.1:55320
That address refers to the loopback interface from the perspective of the container. It does not necessarily refer to the WSL host or Minikube from inside the Docker container.

Inspect the server:

bash
kubectl config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.server}{"\n"}'
Test from the exact agent image:

bash
docker run --rm \
  --network host \
  -v "$HOME/tfc-agent-kube:/home/tfc-agent/.kube:ro" \
  -e KUBECONFIG=/home/tfc-agent/.kube/config \
  hashicorp/tfc-agent:1.30.1 \
  sh -lc 'wget -qO- --no-check-certificate https://127.0.0.1:55320/version'
If the image does not contain wget, use a temporary diagnostic container on the same network:

bash
docker run --rm \
  --network host \
  curlimages/curl:latest \
  -k https://127.0.0.1:55320/version
Do not treat host-side success as proof of agent-side connectivity. The test must run from the same network namespace and use the same address the provider will use.

If 127.0.0.1:55320 fails from the agent container, test the Minikube Docker IP:

bash
docker run --rm \
  --network host \
  curlimages/curl:latest \
  -k https://192.168.67.2:8443/version
The exact port may differ, so inspect the endpoint in the kubeconfig and Minikube status output. Use the address that is reachable from the agent container, then regenerate or edit the agent-specific kubeconfig.

9. Execution workflow
The following commands are local CLI commands. They submit or inspect HCP Terraform runs where appropriate:

bash
cd ~/tf-learning/tf03-terraform-argocd-gitops

make verify-prereqs
make tf-fmt
make tf-init
make tf-validate
Then bootstrap Argo CD:

bash
make tf-bootstrap-argocd
Wait for the HCP Agent to process the job. The Terraform command may remain attached while HCP Terraform performs the remote operation.

Then verify the CRD:

bash
kubectl get crd applications.argoproj.io
kubectl get pods -n argocd
Create the root Application:

bash
make tf-apply-root
Finally:

bash
make verify-argocd
make verify-root
make verify-app
make tf-output
A normal day-to-day application change should now look like:

bash
cd ~/path/to/gitops-repo

# Edit a Deployment, Service, or other Git-managed object.
git add .
git commit -m "Update hello app"
git push origin main
No Terraform apply is required for that application change.

10. Verification commands
Argo CD control plane
bash
kubectl get pods -n argocd
kubectl get svc -n argocd
kubectl get crd applications.argoproj.io
For more detail:

bash
kubectl get pods -n argocd -o wide
kubectl describe pods -n argocd
Root and child Applications
bash
kubectl get applications -n argocd
Expected conceptual result:

text
NAME              SYNC STATUS   HEALTH STATUS
hello-app         Synced        Healthy
root-app-of-apps  Synced        Healthy
The exact output may initially show Progressing while Argo CD is creating resources.

bash
kubectl describe application root-app-of-apps -n argocd
kubectl describe application hello-app -n argocd
Using JSONPath:

bash
kubectl get application root-app-of-apps -n argocd \
  -o jsonpath='{.status.sync.status}{" "}{.status.health.status}{"\n"}'

kubectl get application hello-app -n argocd \
  -o jsonpath='{.status.sync.status}{" "}{.status.health.status}{"\n"}'
Application workload
bash
kubectl get namespace hello-app
kubectl get all -n hello-app
kubectl get deployment hello-app -n hello-app
kubectl rollout status deployment/hello-app -n hello-app
Test the service:

bash
kubectl port-forward -n hello-app service/hello-app 8080:80
In another terminal:

bash
curl http://127.0.0.1:8080
Expected response:

text
hello from Terraform and Argo CD
11. Troubleshooting guide
HCP Agent cannot find local module paths
The remote run receives the Terraform working directory uploaded by the CLI. A path such as:

text
source = "../../modules/argocd-bootstrap"
works only if that module is inside the uploaded configuration tree and the relative path resolves inside that tree.

For the first implementation, keep all resources in main.tf. Later, package a module inside the same repository and configure the HCP Terraform working directory so the module is included.

Provider cannot find kubeconfig
Confirm the agent mount:

bash
docker inspect hcp-agent-minikube \
  --format '{{json .Mounts}}'
Confirm the file exists on the host:

bash
ls -l "$HOME/tfc-agent-kube/config"
Confirm the file exists inside a diagnostic container:

bash
docker run --rm \
  -v "$HOME/tfc-agent-kube:/home/tfc-agent/.kube:ro" \
  alpine:latest \
  ls -l /home/tfc-agent/.kube/config
Terraform should use:

text
kubeconfig_path = "/home/tfc-agent/.kube/config"
Kubeconfig references missing certificates
Use the embedded configuration approach:

bash
kubectl config view \
  --raw \
  --flatten \
  --minify \
  --context=minikube \
  > "$HOME/tfc-agent-kube/config"
If you instead mount certificate files, the paths in the kubeconfig must exist inside the container exactly as written. That is more fragile than embedding the data.

Agent cannot reach Minikube API
Check the configured endpoint:

bash
kubectl config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.server}{"\n"}'
Then test that endpoint from a container. A host command such as:

bash
curl -k https://127.0.0.1:55320/version
does not prove that a separate container can reach it.

Argo CD cannot reach GitHub
Check the repository URL from outside Kubernetes:

bash
git ls-remote https://github.com/YOUR_GITHUB_USERNAME/tf03-gitops-repo.git
Then inspect the repository server:

bash
kubectl logs -n argocd \
  -l app.kubernetes.io/name=argocd-repo-server \
  --tail=100
For a public repository, the URL must be correct and accessible from the Minikube environment.

Repository path is wrong
The root Application path must contain child Application YAML files:

text
environments/dev/applications
The child Application path must contain application workload YAML:

text
apps/hello-app
Check both paths in Git before applying.

Application CRD is unavailable
Run:

bash
kubectl get crd applications.argoproj.io
kubectl wait \
  --for=condition=Established \
  crd/applications.argoproj.io \
  --timeout=120s
If the CRD is absent, inspect the Helm release:

bash
helm list -n argocd
helm status argocd -n argocd
kubectl get events -n argocd --sort-by=.lastTimestamp
Then rerun:

bash
make tf-bootstrap-argocd
Helm release times out
Inspect Minikube capacity:

bash
minikube status
kubectl top nodes 2>/dev/null || true
kubectl get pods -n argocd
kubectl describe pods -n argocd
kubectl get events -n argocd --sort-by=.lastTimestamp
For a small local cluster, ensure enough CPU and memory:

bash
minikube config set cpus 4
minikube config set memory 6144
Changing Minikube resource settings may require recreating the cluster, so do not run a destructive Minikube command automatically.

Namespace ownership conflict
If Terraform creates hello-app while the Git repository also contains namespace.yaml, ownership is split and drift may occur.

Choose one owner. This implementation chooses Argo CD and Git. Terraform owns only argocd.

Application is Synced but not Healthy
Inspect:

bash
kubectl describe application hello-app -n argocd
kubectl get pods -n hello-app
kubectl describe pod -n hello-app
kubectl logs -n hello-app deployment/hello-app
Common causes include:

Image pull failure.

Readiness probe failure.

Insufficient Minikube resources.

Incorrect Service selector.

Invalid container port.

Namespace not created.

HCP Terraform run is queued
Check:

The agent container is running.

Agent logs show it is waiting for jobs.

The workspace is configured for Agent execution mode.

The selected agent pool is hcp-agent-minikube-wsl-pool.

The registered agent belongs to that pool.

The agent token has not expired or been revoked.

Inspect:

bash
docker logs -f hcp-agent-minikube
12. README content
Create README.md in the TF-03 repository with this initial content:

text
# TF-03: Terraform and GitOps with Argo CD

## Overview

TF-03 demonstrates a cost-free local GitOps workflow using:

- Terraform
- HCP Terraform remote state
- HCP Terraform Agent execution
- Minikube with the Docker driver
- Kubernetes
- Helm
- Argo CD
- A Git repository containing application manifests
- The app-of-apps pattern

No AWS resources are created by this project.

## Core idea

Terraform performs the platform bootstrap:

1. Terraform creates the `argocd` namespace.
2. Terraform installs Argo CD with the Helm provider.
3. Terraform creates one root Argo CD `Application`.
4. The root Application points to the GitOps repository.
5. Argo CD discovers child Application manifests.
6. Child Applications deploy application resources from Git.

After the bootstrap, application changes are made through Git commits. Argo CD continuously reconciles the Kubernetes cluster to match Git. Terraform is not used for normal application deployments.

## Ownership boundaries

| Resource | Owner |
|---|---|
| `argocd` namespace | Terraform |
| Argo CD Helm release | Terraform |
| Argo CD CRDs | Argo CD Helm release |
| Root Application | Terraform |
| Child Applications | Argo CD from Git |
| Application namespaces | Argo CD from Git |
| Deployments | Argo CD from Git |
| Services | Argo CD from Git |
| ConfigMaps | Argo CD from Git |

Terraform and Argo CD must not manage the same Kubernetes object.

## Architecture

```mermaid
flowchart TD
    TF[Terraform CLI] --> HCP[HCP Terraform]
    HCP --> Agent[HCP Terraform Agent]
    Agent --> Kubeconfig[Agent kubeconfig]
    Kubeconfig --> MiniKube[Minikube Kubernetes API]

    Agent --> Namespace[Terraform-managed argocd namespace]
    Agent --> Helm[Terraform Helm provider]
    Helm --> ArgoCD[Argo CD Helm release]

    Agent --> Root[Terraform-managed root Application]
    Root --> Git[GitOps repository]

    Git --> Child[Child Application manifests]
    Child --> App[Argo CD-managed hello application]
    App --> MiniKube
```

## GitOps repository

The GitOps repository contains:

```text
gitops-repo/
├── apps/
│   └── hello-app/
│       ├── namespace.yaml
│       ├── deployment.yaml
│       └── service.yaml
└── environments/
    └── dev/
        └── applications/
            └── hello-app.yaml
```

The root Application watches:

```text
environments/dev/applications
```

The child `hello-app` Application watches:

```text
apps/hello-app
```

## Terraform bootstrap sequence

The Argo CD Application CRD is installed by the Argo CD Helm release. Because `kubernetes_manifest` validates custom resources against the live Kubernetes API, the initial setup uses two applies:

```bash
make tf-fmt
make tf-init
make tf-validate
make tf-bootstrap-argocd
kubectl get crd applications.argoproj.io
make tf-apply-root
```

The targeted bootstrap command is used only to install Argo CD and its CRDs. Normal Terraform changes use:

```bash
make tf-plan
make tf-apply
```

## Verification

```bash
make verify-prereqs
make verify-argocd
make verify-root
make verify-app
```

Manual checks:

```bash
kubectl get pods -n argocd
kubectl get applications -n argocd
kubectl get all -n hello-app
kubectl describe application hello-app -n argocd
```

Test the application:

```bash
kubectl port-forward -n hello-app service/hello-app 8080:80
curl http://127.0.0.1:8080
```

Expected response:

```text
hello from Terraform and Argo CD
```

## Local and remote execution

These commands are launched locally:

```bash
make tf-fmt
make tf-init
make tf-validate
make tf-plan
make tf-bootstrap-argocd
make tf-apply
```

Terraform runs that create or modify Kubernetes resources are executed by HCP Terraform through the HCP Terraform Agent. The agent runs on the WSL host and connects to Minikube through the agent-visible kubeconfig.

The Terraform providers use:

```text
/home/tfc-agent/.kube/config
```

inside the agent container.

## Challenges and solutions

### Remote module paths

CLI-driven remote runs do not automatically see arbitrary local directories. The first implementation uses a self-contained Terraform root module to avoid inaccessible relative module paths.

### Kubeconfig certificates

The Minikube kubeconfig may reference certificate files under `.minikube`. The agent uses a flattened kubeconfig with embedded certificate data so the container does not need the host certificate paths.

### WSL2 and Docker networking

A Kubernetes API endpoint using `127.0.0.1` must be tested from the agent container, not only from the WSL host. Container network namespaces can interpret loopback differently.

### CRD bootstrap ordering

The Argo CD Application CRD must exist before the root Application can be created. The implementation installs Argo CD first and then applies the root Application.

## Learning outcomes

This project demonstrates:

- Terraform remote state with HCP Terraform.
- HCP Terraform Agent execution.
- Terraform Kubernetes provider configuration.
- Terraform Helm provider configuration.
- Helm-based Argo CD installation.
- App-of-apps bootstrapping.
- Git as the application source of truth.
- Argo CD automated synchronization.
- Terraform and Argo CD ownership boundaries.
- Kubernetes API connectivity from a container.
- WSL2 and Docker networking troubleshooting.
- Cost-conscious local platform engineering.

## Cleanup

The destructive command requires explicit confirmation:

```bash
make tf-destroy
```

After Terraform removes the root Application and Argo CD Helm release, application resources may require verification because Argo CD finalizers can affect deletion behavior.

## Future work

- Terraform-managed ResourceQuota, LimitRange, and VPA.
- Policy-as-code with Sentinel or OPA.
- Drift detection and governance.
- Private Git repository credentials.
- Multi-environment GitOps.
- An EKS-based variant.
- API-driven HCP Terraform workflows.
- Operational validation with Ansible.
13. First implementation checkpoint
Do not implement everything at once. Complete only this first checkpoint:

bash
make verify-prereqs
make tf-fmt
make tf-init
make tf-validate
Then verify the agent’s kubeconfig and API connectivity:

bash
kubectl config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.server}{"\n"}'

kubectl get nodes
After you have confirmed that the GitOps repository is public, the agent-specific kubeconfig is embedded, and the agent container can reach the Kubernetes API, run:

bash
make tf-bootstrap-argocd
Do not run make tf-apply-root until this succeeds:

bash
kubectl get crd applications.argoproj.io
kubectl get pods -n argocd