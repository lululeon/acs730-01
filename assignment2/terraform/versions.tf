terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }

  backend "s3" {
    bucket       = "acs730-tfstate-946258861229-946258861229-us-east-1-an"
    key          = "assignment2/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}
