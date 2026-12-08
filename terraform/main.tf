terraform {
  required_version = ">= 1.6"

  required_providers {
    runpod = {
      source  = "runpod/runpod"
      version = "~> 2.0"
    }
  }
}

# API key is read from the RUNPOD_API_KEY environment variable. It is
# deliberately not a variable, so it can never land in a .tfvars file.
provider "runpod" {}

resource "runpod_pod" "this" {
  name  = var.pod_name
  image = var.image
  args  = var.args

  gpu_type_id = var.gpu_type_id
  gpu_count   = var.gpu_count
  cloud       = var.cloud # always set explicitly: the server default is SECURE

  disk            = var.disk_gb
  data_center_ids = length(var.data_center_ids) > 0 ? var.data_center_ids : null
  ports           = var.ports

  # No SSH/Jupyter provisioning this phase.
  start_ssh     = false
  start_jupyter = false
}
