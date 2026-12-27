output "database_host" {
  description = "Hostname of the default branch's read-write endpoint."
  value       = neon_project.this.primary_compute.host
}

output "database_name" {
  description = "Default database name."
  value       = neon_project.this.database_name
}

output "database_user" {
  description = "Default database role."
  value       = neon_project.this.database_user
}
