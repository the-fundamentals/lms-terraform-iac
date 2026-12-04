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

# "rds" | "docker". Password → SSM via TF_VAR_db_password; EC2 pulls at boot when docker.
database_type = "docker"
