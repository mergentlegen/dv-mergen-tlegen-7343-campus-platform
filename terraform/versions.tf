terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # State is local (terraform.tfstate, gitignored). It is never committed.
}

provider "aws" {
  region = var.region
  # Credentials: AWS_PROFILE=dv-mergen on the laptop; nothing is configured here.

  default_tags {
    tags = {
      Project   = var.prefix
      ManagedBy = "terraform"
      Repo      = var.github_repo
    }
  }
}

data "aws_caller_identity" "current" {}
