variable "aws_region" {
  description = "AWS region for Assignment 2 resources."
  type        = string
  default     = "us-east-1"
}

variable "instance_count" {
  description = "Number of web server instances to launch. Two proves dynamic inventory discovery."
  type        = number
  default     = 2
}

variable "instance_type" {
  description = "EC2 instance type for web servers."
  type        = string
  default     = "t3.micro"
}

variable "ami_id" {
  description = "Optional AMI ID override (e.g. a Packer golden AMI). Empty resolves latest Amazon Linux 2023."
  type        = string
  default     = ""
}

variable "app_port" {
  description = "HTTP port exposed by the web server security group."
  type        = number
  default     = 80
}
