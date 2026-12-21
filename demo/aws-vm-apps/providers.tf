provider "aws" {
  region = var.aws_region

  default_tags {
    tags = merge(var.tags, {
      Service     = var.service_name
      Environment = var.environment
      ManagedBy   = "terraform"
    })
  }
}

data "aws_partition" "current" {}
