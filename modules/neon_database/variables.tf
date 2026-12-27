variable "project_name" {
  type        = string
  nullable    = false
  description = "Name of the project"
}

variable "environment" {
  type        = string
  nullable    = false
  description = "Environment (Dev, CT, Prod)"
}
