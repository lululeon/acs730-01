# Resolve latest Amazon Linux 2023 AMI dynamically via SSM Parameter Store.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  effective_ami_id = var.ami_id != "" ? var.ami_id : nonsensitive(data.aws_ssm_parameter.al2023.value)
}

resource "aws_security_group" "web" {
  name        = "acs730-assignment2-sg"
  description = "ACS730 Assignment 2 web servers -- HTTP only, no port 22 (managed via SSM)"

  # Deliberately no SSH (port 22) ingress rule. Ansible connects over AWS Systems
  # Manager (outbound HTTPS from the instance via LabInstanceProfile).
  ingress {
    description = "HTTP web traffic"
    from_port   = var.app_port
    to_port     = var.app_port
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow outbound HTTPS for SSM agent and OS package repositories"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "acs730-assignment2-sg"
  }
}

resource "aws_instance" "web" {
  count                  = var.instance_count
  ami                    = local.effective_ami_id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.web.id]

  # Academy-provided instance profile enabling SSM Session Manager registration.
  iam_instance_profile = "LabInstanceProfile"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  # Tag contract consumed by assignment2/ansible/inventory/assignment2.aws_ec2.yml.
  tags = {
    Name       = "acs730-assn2-web-${count.index}"
    Project    = "acs730"
    Assignment = "assignment2"
    Role       = "web"
  }
}
