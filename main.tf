data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)

  # Fixed identifier for the API server. The instance ID changes on replacement; this does not.
  api_server_identifier = "98eeaef1-b2e2-426e-bda3-d856ef1c5860"
}

#region VPC -------------------------------------------------------------------------------------------

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "${var.project_name}-${var.environment}-vpc"
  cidr = var.vpc_cidr

  azs             = local.azs
  public_subnets  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnets = ["10.0.11.0/24", "10.0.12.0/24"]

  enable_nat_gateway = false
  enable_vpn_gateway = false
  create_igw         = true

  map_public_ip_on_launch = true
}

#endregion

#region COGNITO -------------------------------------------------------------------------------------------

resource "random_id" "cognito_domain" {
  byte_length = 4
}

module "cognito" {
  source = "./modules/cognito"

  user_pool_name  = "${var.project_name}-${var.environment}-users"
  app_client_name = "${var.project_name}-${var.environment}-management-web"
  domain_prefix   = "${var.project_name}-${var.environment}-${random_id.cognito_domain.hex}"

  callback_urls = var.cognito_callback_urls
  logout_urls   = var.cognito_logout_urls

  dummy_user_email  = var.cognito_dummy_user_email
  dummy_admin_email = var.cognito_dummy_admin_email
  dummy_password    = var.cognito_dummy_password
}

#endregion

#region S3 -------------------------------------------------------------------------------------------

module "s3_landing_zone" {
  source = "terraform-aws-modules/s3-bucket/aws"

  bucket = "${var.project_name}-${var.environment}-${var.uniqueness_token}-landing-zone"

  force_destroy     = true
  block_public_acls = false
  cors_rule = [
    {
      allowed_methods = ["GET", "PUT", "POST"],
      allowed_origins = ["http://localhost:3000"],
      allowed_headers = ["*"]
    }
  ]

  lifecycle_rule = [
    {
      id                                     = "expire-landing-zone-objects"
      enabled                                = true
      filter                                 = {}
      abort_incomplete_multipart_upload_days = 1
      expiration = {
        days = 3
      }
    }
  ]
}

module "s3_public" {
  source = "terraform-aws-modules/s3-bucket/aws"

  bucket = "${var.project_name}-${var.environment}-${var.uniqueness_token}-public"

  force_destroy = true

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false

  attach_policy = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PublicReadGetObject"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource  = "arn:aws:s3:::${var.project_name}-${var.environment}-${var.uniqueness_token}-public/*"
      }
    ]
  })

  cors_rule = [
    {
      allowed_methods = ["GET", "PUT", "POST"],
      allowed_origins = ["http://localhost:3000"],
      allowed_headers = ["*"]
    }
  ]
}

#endregion -------------------------------------------------------------------------------------------

#region RDS -------------------------------------------------------------------------------------------

# Completely disabled and to be replaced with another cheaper service

# resource "aws_security_group" "rds" {
#   count = local.use_rds ? 1 : 0

#   name        = "${var.project_name}-${var.environment}-rds"
#   description = "Postgres access for LMS"
#   vpc_id      = module.vpc.vpc_id

#   ingress {
#     from_port       = 5432
#     to_port         = 5432
#     protocol        = "tcp"
#     security_groups = [aws_security_group.ec2.id] // Only allow traffic from EC2.
#   }

#   egress {
#     from_port   = 0
#     to_port     = 0
#     protocol    = "-1"
#     cidr_blocks = ["0.0.0.0/0"]
#   }
# }

# module "db" {
#   count = local.use_rds ? 1 : 0

#   source = "terraform-aws-modules/rds/aws"

#   identifier = "${var.project_name}-${var.environment}-rds"

#   engine            = "postgres"
#   engine_version    = "18.6" # `aws rds describe-db-engine-versions --engine postgres --query 'DBEngineVersions[].EngineVersion'`
#   family            = "postgres18"
#   instance_class    = "db.t4g.micro"
#   allocated_storage = 20
#   storage_type      = "gp3"

#   db_name  = "${var.project_name}_${var.environment}_db"
#   username = "lms_admin"
#   port     = "5432"

#   iam_database_authentication_enabled = true
#   password_wo                         = var.db_password
#   password_wo_version                 = 1
#   manage_master_user_password         = false # By default, the module will store the password in Secrets Manager

#   performance_insights_enabled = false
#   database_insights_mode       = null
#   skip_final_snapshot          = true
#   deletion_protection          = false
#   backup_retention_period      = 1

#   # VPC & Network
#   vpc_security_group_ids = [aws_security_group.rds[0].id]
#   subnet_ids             = module.vpc.private_subnets
#   create_db_subnet_group = true
#   publicly_accessible    = false
#   storage_encrypted      = true
# }

#endregion

#region Neon -------------------------------------------------------------------------------------------

module "neon_database" {
  source = "./modules/neon_database"

  project_name = var.project_name
  environment  = var.environment
}

#endregion

#region EC2 -------------------------------------------------------------------------------------------

data "aws_ssm_parameter" "al2023_arm64" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

resource "aws_security_group" "ec2" {
  name        = "${var.project_name}-${var.environment}-ec2"
  description = "EC2 Access for VPC"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# # Instance role: stable name (no prefix) so console/SSM docs stay predictable.
# # rds-db:connect is required for the AWS JDBC IAM plugin inside Docker on this host.
# resource "aws_iam_policy" "ec2_rds_connect" {
#   count = local.use_rds ? 1 : 0

#   name        = "${var.project_name}-${var.environment}-ec2-rds-connect"
#   description = "Allow EC2 app to IAM-authenticate to RDS as ${var.rds_iam_username}"

#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Effect   = "Allow"
#         Action   = "rds-db:connect"
#         Resource = "arn:aws:rds-db:${var.aws_region}:${data.aws_caller_identity.current.account_id}:dbuser:${module.db[0].db_instance_resource_id}/${var.rds_iam_username}"
#       }
#     ]
#   })
# }

# Fail plan/apply early on an empty database password.
check "db_password_required" {
  assert {
    condition     = var.db_password != ""
    error_message = "db_password must be non-empty."
  }
}

locals {
  landing_zone_bucket = module.s3_landing_zone.s3_bucket_id
  public_store_bucket = module.s3_public.s3_bucket_id
}

# StorageServiceImpl: presign PUT/GET + HeadObject exists + copy landing→public + delete landing.
# ListBucket required so HeadObject on a missing key returns 404 (not 403).
# GetObject on public covers HeadObject for exists(); PutObject covers copy destination.
resource "aws_iam_policy" "ec2_s3_storage" {
  name        = "${var.project_name}-${var.environment}-ec2-s3-storage"
  description = "Landing-zone + public-store access for the API on EC2"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListPublicStore"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = "arn:aws:s3:::${local.public_store_bucket}"
      },
      {
        Sid      = "ListLandingZone"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = "arn:aws:s3:::${local.landing_zone_bucket}"
      },
      {
        Sid    = "LandingZoneObjects"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:DeleteObject"
        ]
        # public/* only for now (matches current console policy); private/* uploads need this widened
        Resource = "arn:aws:s3:::${local.landing_zone_bucket}/public/*"
      },
      {
        Sid    = "PublicStore"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject"
        ]
        Resource = "arn:aws:s3:::${local.public_store_bucket}/*"
      }
    ]
  })
}

# Boot-time secret pull: init reads the whole env prefix via GetParametersByPath.
resource "aws_iam_policy" "ec2_ssm_parameters" {
  name        = "${var.project_name}-${var.environment}-ec2-ssm-parameters"
  description = "Allow EC2 init to read SSM SecureString secrets under the env prefix"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = [
          "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project_name}/${var.environment}",
          "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project_name}/${var.environment}/*"
        ]
      }
    ]
  })
}

module "ec2_instance" {
  source = "terraform-aws-modules/ec2-instance/aws"

  name = "${var.project_name}-${var.environment}-server"

  enable_volume_tags = false

  instance_tags = {
    Identifier = local.api_server_identifier
  }

  instance_type     = "t4g.small"
  ami_ssm_parameter = data.aws_ssm_parameter.al2023_arm64.name
  # create_spot_instance = true // Keep this enabled for dev, although traffic might be interrupted

  ignore_ami_changes = true

  subnet_id              = module.vpc.public_subnets[0]
  create_security_group  = false
  monitoring             = false
  vpc_security_group_ids = [aws_security_group.ec2.id]

  create_iam_instance_profile = true
  iam_role_name               = "${var.project_name}-${var.environment}-ec2"
  iam_role_use_name_prefix    = false
  iam_role_policies = {
    SSM           = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    S3Storage     = aws_iam_policy.ec2_s3_storage.arn
    SSMParameters = aws_iam_policy.ec2_ssm_parameters.arn
    # RDSConnect  = aws_iam_policy.ec2_rds_connect[0].arn
  }

  # Hop limit 2: Docker bridge is an extra hop; IMDSv2 default of 1 blocks
  # InstanceProfileCredentialsProvider inside containers.
  metadata_options = {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/scripts/ec2-init.sh.tftpl", {
    api_domain = "api.${var.domain_name}"
  })
  user_data_replace_on_change = true
}

#endregion

#region Route53 primary hosted zone -------------------------------------------------------------------------------------

resource "aws_route53_zone" "fundamentals_io_vn" {
  name = var.domain_name
}

#endregion

#region EC2 IP Address Dynamic Step Functions Assigner -------------------------------------------------------------------------------------

resource "aws_route53_record" "api" {
  zone_id = aws_route53_zone.fundamentals_io_vn.zone_id
  name    = "api.${var.domain_name}"
  type    = "A"
  ttl     = 60
  records = [coalesce(module.ec2_instance.public_ip, "192.0.2.1")] # If EC2 is stopped, then use a placeholder IP (don't fail the apply)

  lifecycle {
    ignore_changes = [records]
  }
}

module "ec2_dynamic_ip_assigner" {
  source = "terraform-aws-modules/step-functions/aws"

  name                     = "${var.project_name}-${var.environment}-ec2-dynamic-ip-assigner"
  attach_policy_statements = true
  policy_statements = {
    describe_instance = {
      effect    = "Allow",
      actions   = ["ec2:DescribeInstances"],
      resources = ["*"]
    }
    update_route53_dns = {
      effect    = "Allow",
      actions   = ["route53:changeResourceRecordSets"],
      resources = [aws_route53_zone.fundamentals_io_vn.arn]
    }
  }
  definition = <<EOF
{
  "Comment": "Point api DNS at the instance's current public IP",
  "QueryLanguage": "JSONata",
  "StartAt": "Get public IP",
  "States": {
    "Get public IP": {
      "Type": "Task",
      "Resource": "arn:aws:states:::aws-sdk:ec2:describeInstances",
      "Arguments": {
        "InstanceIds": ["{% $states.input.detail.`instance-id` %}"]
      },
      "Output": {
        "publicIp": "{% $states.result.Reservations[0].Instances[0].PublicIpAddress %}",
        "isApiServer": "{% '${local.api_server_identifier}' in $states.result.Reservations[0].Instances[0].Tags[Key='Identifier'].Value %}"
      },
      "Next": "Check Instance Tag"
    },
    "Check Instance Tag": {
      "Type": "Choice",
      "Choices": [
        { "Condition": "{% $states.input.isApiServer %}", "Next": "Update DNS record" }
      ],
      "Default": "Skip"
    },
    "Skip": { "Type": "Succeed" },
    "Update DNS record": {
      "Type": "Task",
      "Resource": "arn:aws:states:::aws-sdk:route53:changeResourceRecordSets",
      "Arguments": {
        "HostedZoneId": "${aws_route53_zone.fundamentals_io_vn.zone_id}",
        "ChangeBatch": {
          "Changes": [{
            "Action": "UPSERT",
            "ResourceRecordSet": {
              "Name": "api.${var.domain_name}",
              "Type": "A",
              "Ttl": 60,
              "ResourceRecords": [{ "Value": "{% $states.input.publicIp %}" }]
            }
          }]
        }
      },
      "End": true
    }
  }
}
EOF
}

resource "aws_cloudwatch_event_rule" "ec2_state_running" {
  name        = "${var.project_name}-${var.environment}-ec2-state-running"
  description = "Capture EC2 state switching to running"

  event_bus_name = "default"
  event_pattern = jsonencode({
    "source" : ["aws.ec2"],
    "detail-type" : ["EC2 Instance State-change Notification"],
    "detail" : {
      "state" : ["running"]
    }
  })
}

resource "aws_cloudwatch_event_target" "ec2_state_running" {
  rule     = aws_cloudwatch_event_rule.ec2_state_running.name
  arn      = module.ec2_dynamic_ip_assigner.state_machine_arn
  role_arn = aws_iam_role.ec2_state_running.arn
}

resource "aws_iam_role" "ec2_state_running" {
  name = "${var.project_name}-${var.environment}-ec2-state-running-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "events.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "ec2_state_running" {
  name = "${var.project_name}-${var.environment}-ec2-state-running-policy"
  role = aws_iam_role.ec2_state_running.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect   = "Allow",
      Action   = ["states:StartExecution"],
      Resource = "${module.ec2_dynamic_ip_assigner.state_machine_arn}"
    }]
  })
}

#endregion

#region EC2 Scheduler -------------------------------------------------------------------------------------

resource "aws_iam_role" "ec2_instance_scheduled_scaling" {
  name = "${var.project_name}-${var.environment}-server-scheduler"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "scheduler.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "ec2_instance_scheduled_scaling" {
  name = "stop-server"
  role = aws_iam_role.ec2_instance_scheduled_scaling.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:StopInstances"]
        Resource = module.ec2_instance.arn
      }
    ]
  })
}

resource "aws_scheduler_schedule" "ec2_instance_scheduled_scaling" {
  name                = "${var.project_name}-${var.environment}-server-scheduled-scaling"
  schedule_expression = "rate(1 hour)"
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.ec2_instance_scheduled_scaling.arn
    input    = jsonencode({ InstanceIds = [module.ec2_instance.id] })
  }
  flexible_time_window {
    mode = "OFF"
  }
}

#endregion

# OIDC provider is owned by bootstrap CloudFormation (account-wide; only one allowed).
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

#region Core API Deployment -------------------------------------------------------------------------------------------

# GitHub Actions runner role for lms-core-api
data "aws_iam_policy_document" "github_oidc_trust_core_api" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:the-fundamentals/lms-core-api:*"]
    }
  }
}

resource "aws_iam_role" "github_deploy_core_api" {
  name               = "github-actions-lms-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_oidc_trust_core_api.json
}

resource "aws_iam_role_policy" "github_deploy_core_api" {
  name = "ssm-deploy"
  role = aws_iam_role.github_deploy_core_api.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["ssm:SendCommand"]
        Resource = [
          "arn:aws:ec2:${var.aws_region}:${data.aws_caller_identity.current.account_id}:instance/${module.ec2_instance.id}",
          "arn:aws:ssm:${var.aws_region}::document/AWS-RunShellScript"
        ]
      },
      {
        Effect = "Allow"
        Action = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = [
          "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project_name}/${var.environment}/deploy",
          "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project_name}/${var.environment}/deploy/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:GetCommandInvocation"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstanceStatus"]
        Resource = "*"
      }
    ]
  })
}

moved {
  from = aws_iam_role.github_deploy
  to   = aws_iam_role.github_deploy_core_api
}

moved {
  from = aws_iam_role_policy.github_deploy_ssm
  to   = aws_iam_role_policy.github_deploy_core_api
}

#endregion

#region Web Management Deployment -------------------------------------------------------------------------------------------

# GitHub Actions runner role for lms-web-management
data "aws_iam_policy_document" "github_oidc_trust_web_management" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:the-fundamentals/lms-web-management:*"]
    }
  }
}

resource "aws_iam_role" "github_deploy_web_management" {
  name               = "github-actions-lms-web-management-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_oidc_trust_web_management.json
}

# Amplify Hosting with no repository connected: nothing deploys on push.
# GitHub Actions builds the site and uploads it.
resource "aws_amplify_app" "web_management" {
  name = "lms-web-management"

  # Serve index.html for client-side routes.
  custom_rule {
    source = "</^[^.]+$|\\.(?!(css|gif|ico|jpg|js|png|txt|svg|woff|woff2|ttf|map|json|webp)$)([^.]+$)/>"
    status = "200"
    target = "/index.html"
  }
}

resource "aws_amplify_branch" "web_management" {
  for_each    = toset(["dev"])
  app_id      = aws_amplify_app.web_management.id
  branch_name = each.key
}

resource "aws_iam_role_policy" "github_deploy_web_management" {
  name = "amplify-deploy"
  role = aws_iam_role.github_deploy_web_management.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["amplify:CreateDeployment", "amplify:StartDeployment"]
        Resource = [for branch in aws_amplify_branch.web_management : branch.arn]
      },
      {
        Effect   = "Allow"
        Action   = ["amplify:GetJob"]
        Resource = [for branch in aws_amplify_branch.web_management : "${branch.arn}/jobs/*"]
      }
    ]
  })
}

resource "aws_iam_role_policy" "github_read_ssm_web_management" {
  name = "ssm-read"
  role = aws_iam_role.github_deploy_web_management.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = [
          "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project_name}/${var.environment}/web-management",
          "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project_name}/${var.environment}/web-management/*"
        ]
      }
    ]
  })
}

#endregion

#region DB SSM Parameters -------------------------------------------------------------------------------------------

# Neon database credentials only, under /<project>/<env>/db/. Trailing path segment becomes the
# env var and Spring property name (/lms/<env>/db/DB_PASSWORD → DB_PASSWORD).
# SecureString uses value_wo under the hood (not in state). Bump value_wo_version to rotate.
locals {
  db_ssm_parameters = {
    DB_URL      = local.db_url
    DB_USERNAME = module.neon_database.database_user
  }
}

resource "aws_ssm_parameter" "db" {
  for_each = local.db_ssm_parameters

  name             = "/${var.project_name}/${var.environment}/db/${each.key}"
  type             = "SecureString"
  value_wo         = each.value
  value_wo_version = 2
}

# Separate because an ephemeral value cannot go in a for_each map.
resource "aws_ssm_parameter" "db_password" {
  name             = "/${var.project_name}/${var.environment}/db/DB_PASSWORD"
  type             = "SecureString"
  value_wo         = module.neon_database.database_password
  value_wo_version = 2
}

moved {
  from = module.db_ssm_parameters["DB_URL"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.db["DB_URL"]
}

moved {
  from = module.db_ssm_parameters["DB_USERNAME"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.db["DB_USERNAME"]
}

moved {
  from = module.db_ssm_parameters["DB_PASSWORD"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.db_password
}

#endregion

#region Cognito SSM Parameters --------------------------------------------------------------------------------------

# Used by EC2: the API reads these at startup from /<project>/<env>/cognito/.
# Not secrets, so plain String parameters.
locals {
  cognito_ssm_parameters = {
    COGNITO_USER_POOL_ID  = local.cognito_pool_id
    COGNITO_APP_CLIENT_ID = local.cognito_client_id
    COGNITO_BASE_DOMAIN   = local.cognito_hosted_ui_url
    COGNITO_JWT_DOMAIN    = local.cognito_jwt_domain
  }
}

resource "aws_ssm_parameter" "cognito" {
  for_each = local.cognito_ssm_parameters

  name           = "/${var.project_name}/${var.environment}/cognito/${each.key}"
  type           = "String"
  insecure_value = each.value
}

moved {
  from = module.cognito_ssm_parameters["COGNITO_USER_POOL_ID"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.cognito["COGNITO_USER_POOL_ID"]
}

moved {
  from = module.cognito_ssm_parameters["COGNITO_APP_CLIENT_ID"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.cognito["COGNITO_APP_CLIENT_ID"]
}

moved {
  from = module.cognito_ssm_parameters["COGNITO_BASE_DOMAIN"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.cognito["COGNITO_BASE_DOMAIN"]
}

moved {
  from = module.cognito_ssm_parameters["COGNITO_JWT_DOMAIN"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.cognito["COGNITO_JWT_DOMAIN"]
}

#endregion

#region Deploy SSM Parameters ---------------------------------------------------------------------------------------

# Used by GitHub Actions: the lms-core-api deploy looks up the instance to target,
# so a replaced instance needs no manual GitHub variable update.
locals {
  deploy_ssm_parameters = {
    EC2_INSTANCE_ID = module.ec2_instance.id
  }
}

resource "aws_ssm_parameter" "deploy" {
  for_each = local.deploy_ssm_parameters

  name           = "/${var.project_name}/${var.environment}/deploy/${each.key}"
  type           = "String"
  insecure_value = each.value
}

moved {
  from = module.deploy_ssm_parameters["EC2_INSTANCE_ID"].aws_ssm_parameter.this[0]
  to   = aws_ssm_parameter.deploy["EC2_INSTANCE_ID"]
}

#endregion

#region Web Management SSM Parameters --------------------------------------------------------------------------------

# The workflow reads the app ID from here, so recreating the app needs no GitHub change.
resource "aws_ssm_parameter" "web_management_amplify_app_id" {
  name           = "/${var.project_name}/${var.environment}/web-management/AMPLIFY_APP_ID"
  type           = "String"
  insecure_value = aws_amplify_app.web_management.id
}

# Build-time settings for lms-web-management. They end up in the browser bundle, so none are secret.
locals {
  web_management_ssm_parameters = {
    VITE_COGNITO_AUTHORITY = local.cognito_authority
    VITE_COGNITO_CLIENT_ID = local.cognito_client_id
    # HTTPS through Caddy: the Amplify site cannot call a plain http address.
    VITE_API_BASE_URL          = "https://api.${var.domain_name}"
    VITE_PUBLIC_ASSET_BASE_URL = local.public_asset_base_url
  }
}

resource "aws_ssm_parameter" "web_management" {
  for_each = local.web_management_ssm_parameters

  name           = "/${var.project_name}/${var.environment}/web-management/${each.key}"
  type           = "String"
  insecure_value = each.value
}

#endregion
