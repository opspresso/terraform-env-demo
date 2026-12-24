terraform {
  required_version = "1.17.3"

  # HCP Terraform·TFE workspace에서 실행하려면 이 backend 블록을 cloud 블록으로 바꿉니다. 두 블록은 함께 쓸 수 없습니다.
  backend "s3" {
    region       = "ap-northeast-2"
    bucket       = "terraform-workshop-396608815058"
    key          = "backend/demo/aws-vm-apps-demo/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

provider "aws" {
  region = local.region

  default_tags {
    tags = local.tags
  }
}
