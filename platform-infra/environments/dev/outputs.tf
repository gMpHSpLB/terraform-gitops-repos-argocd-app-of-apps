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