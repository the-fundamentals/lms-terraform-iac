# terraform.tfvars
aws_region   = "us-east-1"
project_name = "lms"
environment  = "dev"

vpc_cidr = "10.0.0.0/16"
az_count = 2

web_app_origins = [
  "http://localhost:3000",
  "https://dev-admin.fundamentals.io.vn"
]

cognito_callback_urls = [
  "http://localhost:3000/callback",
  "http://localhost:8080/swagger-ui/oauth2-redirect.html",
  "http://localhost:3000/sign-in",
  "https://api.fundamentals.io.vn/swagger-ui/oauth2-redirect.html",
  "https://dev-admin.fundamentals.io.vn/sign-in"
]

cognito_logout_urls = [
  "http://localhost:3000/",
  "https://dev-admin.fundamentals.io.vn/sign-in"
]

# Password → SSM via TF_VAR_db_password; EC2 pulls at boot.
