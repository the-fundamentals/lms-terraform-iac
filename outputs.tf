output "cognito_user_pool_id" {
  description = "Cognito user pool ID"
  value       = module.cognito.user_pool_id
}

output "cognito_app_client_id" {
  description = "Cognito website app client ID"
  value       = module.cognito.app_client_id
}

output "cognito_hosted_ui_domain" {
  description = "Cognito hosted UI domain"
  value       = module.cognito.hosted_ui_domain
}

output "public_s3_bucket" {
  value       = module.s3_public.s3_bucket_id
  description = "Name of the Public S3 Bucket"
}

locals {
  cognito_pool_id       = module.cognito.user_pool_id
  cognito_client_id     = module.cognito.app_client_id
  cognito_hosted_ui_url = "https://${module.cognito.hosted_ui_domain}"
  cognito_jwt_domain    = "https://cognito-idp.${var.aws_region}.amazonaws.com"
  cognito_authority     = "${local.cognito_jwt_domain}/${local.cognito_pool_id}"

  public_asset_base_url = "https://${module.s3_public.s3_bucket_bucket_regional_domain_name}"

  # Web .env uses the bare public IP. The instance SG allows 80/443, not 8080.
  api_public_ip = module.ec2_instance.public_ip
  api_base_url  = local.api_public_ip == null || local.api_public_ip == "" ? "" : "http://${local.api_public_ip}"

  db_name     = "${var.project_name}_${var.environment}_db"
  rds_address = one(module.db[*].db_instance_address)
  rds_port    = one(module.db[*].db_instance_port)

  # RDS: IAM user + AWS JDBC wrapper (application-dev.yml). Docker: password auth on lms-net.
  db_url = var.database_type == "rds" ? "jdbc:aws-wrapper:postgresql://${local.rds_address}:${local.rds_port}/${local.db_name}" : (
    var.database_type == "docker" ? "jdbc:postgresql://lms-postgres:5432/${local.db_name}" : ""
  )
  db_username = var.database_type == "rds" ? var.rds_iam_username : (
    var.database_type == "docker" ? "lms_app" : ""
  )
  # RDS: IAM token (empty). Docker on EC2: password is fetched from SSM at boot into
  # /etc/lms/db.env — do not re-embed it here. Local .env copies can still use TF_VAR.
  db_password = var.database_type == "rds" ? "" : (
    var.database_type == "docker" ? var.db_password : ""
  )
}

output "web_management_env" {
  description = "lms-web-management/.env — same keys as .env.example"
  value       = <<-EOT
VITE_COGNITO_AUTHORITY=${local.cognito_authority}
VITE_COGNITO_CLIENT_ID=${local.cognito_client_id}
VITE_API_BASE_URL=${local.api_base_url}
# Public CDN/S3 origin for object keys (e.g. avatarKey / bannerKey like public/{uuid}). No trailing slash.
VITE_PUBLIC_ASSET_BASE_URL=${local.public_asset_base_url}
EOT
}

output "core_api_env" {
  description = "lms-core-api/src/main/resources/.env — same keys as .env.example. Sensitive: may contain the Docker Postgres password."
  sensitive   = true
  value       = <<-EOT
COGNITO_USER_POOL_ID=${local.cognito_pool_id}
COGNITO_APP_CLIENT_ID=${local.cognito_client_id}
COGNITO_BASE_DOMAIN=${local.cognito_hosted_ui_url}
COGNITO_CLIENT_FULL_DOMAIN=${local.cognito_hosted_ui_url}
COGNITO_JWT_DOMAIN=${local.cognito_jwt_domain}

DB_URL=${local.db_url}
DB_USERNAME=${local.db_username}
DB_PASSWORD=${local.db_password}

AWS_REGION=${var.aws_region}
SERVER_PORT=8080
EOT
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github_deploy.arn
}

output "ec2_iam_role_name" {
  description = "EC2 instance IAM role (SSM + rds-db:connect)"
  value       = module.ec2_instance.iam_role_name
}