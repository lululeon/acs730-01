output "web_instance_ids" {
  description = "EC2 instance IDs for the Assignment 2 web targets."
  value       = aws_instance.web[*].id
}

output "web_public_ips" {
  description = "Public IP addresses of the Assignment 2 web targets."
  value       = aws_instance.web[*].public_ip
}

output "first_web_public_ip" {
  description = "Public IP of the first web target."
  value       = aws_instance.web[0].public_ip
}

output "security_group_id" {
  description = "Security group ID attached to the web targets."
  value       = aws_security_group.web.id
}

output "effective_ami_id" {
  description = "AMI ID used for the web targets."
  value       = local.effective_ami_id
}
