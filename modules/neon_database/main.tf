resource "neon_project" "this" {
  name      = "${var.project_name}-${var.environment}-neon"
  region_id = "aws-us-east-1"
}

# Ephemeral: the password is read during the run and never stored in state or plan.
ephemeral "neon_role" "owner" {
  project_id = neon_project.this.id
  branch_id  = neon_project.this.branch.id
  name       = neon_project.this.database_user
}
