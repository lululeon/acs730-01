# ACS730 final practice -- supporting AWS infrastructure for the deployed app.
#
# This configuration is VALID Terraform. `terraform validate` passes. That is
# the point: Terraform has no opinion about who can reach your instances.

terraform {
  required_version = "~> 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  description = "Region this configuration targets."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Short project name, used as a prefix for every resource name."
  type        = string
  default     = "acs730-final"
}

variable "vpc_cidr" {
  description = "CIDR block for the application VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "app_port" {
  description = "TCP port the application container listens on."
  type        = number
  default     = 8000
}

variable "node_port" {
  description = "Kubernetes NodePort the Service is exposed on."
  type        = number
  default     = 30080
}

variable "allowed_ingress_cidr" {
  description = "The only CIDR allowed to reach the NodePort, e.g. your workstation's a.b.c.d/32. No default."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.allowed_ingress_cidr)) && var.allowed_ingress_cidr != "0.0.0.0/0"
    error_message = "allowed_ingress_cidr must be a valid IPv4 CIDR and must not be 0.0.0.0/0."
  }
}

locals {
  common_tags = {
    Project   = var.project
    ManagedBy = "terraform"
  }
}

resource "aws_vpc" "app" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, {
    Name = "${var.project}-vpc"
  })
}

resource "aws_subnet" "app" {
  vpc_id            = aws_vpc.app.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 1)
  availability_zone = "${var.aws_region}a"

  tags = merge(local.common_tags, {
    Name = "${var.project}-app"
  })
}

# Only the NodePort, and only from a CIDR the caller supplies. There is no
# default on purpose: a missing value fails the plan instead of opening the port.
resource "aws_security_group" "app" {
  name        = "${var.project}-app"
  description = "Application node access"
  vpc_id      = aws_vpc.app.id

  ingress {
    description = "Kubernetes NodePort from the allowed CIDR only"
    from_port   = var.node_port
    to_port     = var.node_port
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ingress_cidr]
  }

  egress {
    description = "Package and registry traffic within the VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = merge(local.common_tags, {
    Name = "${var.project}-app"
  })
}

output "vpc_id" {
  description = "ID of the application VPC."
  value       = aws_vpc.app.id
}

output "app_security_group_id" {
  description = "ID of the application security group."
  value       = aws_security_group.app.id
}

# Task 5: health signal. A Route 53 health check probes /healthz on the NodePort
# every 30s; CloudWatch publishes HealthCheckStatus every 60s, so period = 60.
variable "app_health_ip" {
  description = "Public IP of the node serving the NodePort, probed by the health check."
  type        = string
  default     = "203.0.113.10"
}

resource "aws_route53_health_check" "app" {
  ip_address        = var.app_health_ip
  port              = var.node_port
  type              = "HTTP"
  resource_path     = "/healthz"
  request_interval  = 30
  failure_threshold = 3

  tags = merge(local.common_tags, { Name = "${var.project}-healthz" })
}

resource "aws_kms_key" "alerts" {
  description         = "${var.project} SNS alerts key"
  enable_key_rotation = true
}

resource "aws_sns_topic" "alerts" {
  name              = "${var.project}-alerts"
  kms_master_key_id = aws_kms_key.alerts.arn
}

resource "aws_cloudwatch_metric_alarm" "app_unhealthy" {
  alarm_name          = "${var.project}-healthz-failing"
  alarm_description   = "/healthz on the NodePort is failing"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  dimensions          = { HealthCheckId = aws_route53_health_check.app.id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
