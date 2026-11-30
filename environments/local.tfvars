# terraform.tfvars
aws_region   = "ap-southeast-1"
project_name = "lms"
environment  = "local"

vpc_cidr = "10.0.0.0/16"
az_count = 3

cognito_callback_urls = [
  "http://localhost:3000/callback",
  "http://localhost:8080/swagger-ui/oauth2-redirect.html",
]

cognito_logout_urls = [
  "http://localhost:3000/",
]

# Opt-in: set both email and password to create bootstrap Cognito users.
cognito_dummy_user_email  = "user@example.com"
cognito_dummy_admin_email = "admin@example.com"
cognito_dummy_password    = "..."

enable_rds = false

# Docker Postgres on EC2 when RDS is off. Password via -var / TF_VAR_docker_postgresql_password.
use_docker_postgresql = true
