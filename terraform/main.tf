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
  # The image entrypoint is `vllm serve`, so args are its arguments.
  args = "${var.model} --host 127.0.0.1 --port 8000 --max-model-len ${var.max_model_len}"

  gpu_type_id = var.gpu_type_id
  gpu_count   = var.gpu_count
  cloud       = var.cloud # always set explicitly: the server default is SECURE

  disk            = var.disk_gb
  data_center_ids = length(var.data_center_ids) > 0 ? var.data_center_ids : null
  ports           = var.ports

  # vLLM reads VLLM_API_KEY like --api-key. Passed via env so the key stays out
  # of the command line / args. Marked sensitive, but note it IS stored in
  # cleartext in the local Terraform state.
  env = {
    VLLM_API_KEY = var.vllm_api_key
  }

  # No SSH: verification uses the RunPod exec API (POST /v2/pods/{id}/exec).
  start_ssh     = false
  start_jupyter = false
}
