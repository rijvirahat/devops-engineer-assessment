output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.app.id
}

output "public_ip" {
  description = "EC2 public IP"
  value       = aws_instance.app.public_ip
}

output "public_dns" {
  description = "EC2 public DNS"
  value       = aws_instance.app.public_dns
}

output "app_url" {
  description = "Application URL"
  value       = "http://${aws_instance.app.public_ip}:${var.app_port}"
}

output "cloudwatch_log_group" {
  description = "CloudWatch log group"
  value       = aws_cloudwatch_log_group.app.name
}
output "github_actions_role_arn" {
  description = "IAM role assumed by GitHub Actions through OIDC"
  value       = aws_iam_role.github_actions.arn
}
