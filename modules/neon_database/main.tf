resource "neon_project" "this" {
  name      = "${var.project_name}-${var.environment}-neon"
  region_id = "aws-us-east-1"
}
