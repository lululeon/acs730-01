provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project    = "acs730"
      Assignment = "assignment2"
      ManagedBy  = "terraform"
    }
  }
}
