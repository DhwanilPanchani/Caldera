variable "pod_name" {
  description = "Pod display name."
  type        = string
  default     = "caldera-gpu-test"
}

variable "gpu_type_id" {
  description = "GPU type id from the RunPod catalog."
  type        = string
  default     = "NVIDIA GeForce RTX 4090"
}

variable "gpu_count" {
  description = "Number of GPUs."
  type        = number
  default     = 1

  validation {
    condition     = var.gpu_count >= 1
    error_message = "gpu_count must be at least 1."
  }
}

variable "cloud" {
  description = "Cloud tier. COMMUNITY is the budgeted tier; the provider/server default would be SECURE."
  type        = string
  default     = "COMMUNITY"

  validation {
    condition     = contains(["COMMUNITY", "SECURE"], var.cloud)
    error_message = "cloud must be COMMUNITY or SECURE."
  }
}

variable "data_center_ids" {
  description = "Preferred data centers (placement hint). Empty lets the scheduler choose."
  type        = list(string)
  default     = []
}

variable "disk_gb" {
  description = "Container (ephemeral) disk in GB."
  type        = number
  default     = 20

  validation {
    condition     = var.disk_gb >= 10
    error_message = "disk_gb must be at least 10."
  }
}

variable "image" {
  description = "Container image, pinned by digest. Placeholder base image; the vLLM image arrives in Phase 4."
  type        = string
  default     = "ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391"
}

variable "args" {
  description = "Arguments passed to the container entrypoint. Keeps the placeholder container alive; unverified against a live pod until Phase 4."
  type        = string
  default     = "sleep infinity"
}

variable "ports" {
  description = "Exposed ports, e.g. [\"8000/http\"]. None this phase."
  type        = list(string)
  default     = []
}
