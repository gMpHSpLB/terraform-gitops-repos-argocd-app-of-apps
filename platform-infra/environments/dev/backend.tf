terraform {
  required_version = ">= 1.15.0"

  cloud {
    organization = "hcrmapp-platform-lab"

    workspaces {
      name = "tf03-argocd-gitops-dev-hcp-agent"
    }
  }
}