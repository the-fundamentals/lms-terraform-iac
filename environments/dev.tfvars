# terraform.tfvars
aws_region   = "us-east-1"
project_name = "lms"
environment  = "dev"

vpc_cidr = "10.0.0.0/16"
az_count = 2

cognito_callback_urls = [
  "http://localhost:3000/callback",
  "http://localhost:8080/swagger-ui/oauth2-redirect.html",
  "http://localhost:3000/sign-in"
]

cognito_logout_urls = [
  "http://localhost:3000/",
]

enable_rds = false

# Docker Postgres on EC2 when RDS is off. Password via -var / TF_VAR_docker_postgresql_password.
use_docker_postgresql = true
