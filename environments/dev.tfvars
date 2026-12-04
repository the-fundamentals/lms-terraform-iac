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

# "rds" | "docker". Password → SSM via TF_VAR_db_password; EC2 pulls at boot when docker.
database_type = "docker"
