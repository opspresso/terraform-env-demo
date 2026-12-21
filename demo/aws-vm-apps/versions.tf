terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40.0, < 7.0.0"
    }
  }

  # TFE / HCP Terraform workspace 연결 (사용 환경에 맞게 수정)
  # cloud {
  #   hostname     = "tfe.example.com"
  #   organization = "my-org"
  #   workspaces {
  #     name = "my-service-prd"
  #   }
  # }
}
