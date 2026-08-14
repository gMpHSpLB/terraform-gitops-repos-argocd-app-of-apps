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