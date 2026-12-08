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
  description = "Container (ephemeral) disk in GB. 50 = ~15.2GB Qwen2.5-7B bf16 weights + HF cache/temp files + vLLM compile/CUDA-graph caches and logs, with headroom."
  type        = number
  default     = 50

  validation {
    condition     = var.disk_gb >= 40
    error_message = "disk_gb must be at least 40 for vLLM plus a 7B model."
  }
}

variable "image" {
  description = "vLLM OpenAI-compatible serving image, pinned by digest (tag v0.34.0). Entrypoint is `vllm serve`."
  type        = string
  default     = "vllm/vllm-openai:v0.34.0@sha256:20fdb089454afbb324efa4110a2c025ff7b27cc1a086e07aa580b18df8ad1ce1"
}

variable "model" {
  description = "Hugging Face model id served by vLLM."
  type        = string
  default     = "Qwen/Qwen2.5-7B-Instruct"
}

variable "max_model_len" {
  description = "vLLM --max-model-len. 8192 leaves KV-cache room on a 24GB RTX 4090 after ~15GB of weights."
  type        = number
  default     = 8192
}

variable "vllm_api_key" {
  description = "API key vLLM requires on /v1 requests. No default: set TF_VAR_vllm_api_key in the environment, never a .tfvars file."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.vllm_api_key) >= 24
    error_message = "vllm_api_key must be at least 24 characters."
  }
}

variable "ports" {
  description = "Exposed ports. Empty on purpose: no HTTP proxy URL and no TCP mapping, so vLLM has no public address."
  type        = list(string)
  default     = []

  validation {
    condition     = !anytrue([for p in var.ports : endswith(p, "/http")])
    error_message = "HTTP port exposure is forbidden: it creates a public proxy URL."
  }
}

variable "ssh_public_key" {
  description = "Public half of the ephemeral per-pod ed25519 key. Set via TF_VAR_ssh_public_key (the private key lives outside the repo)."
  type        = string

  validation {
    condition     = startswith(var.ssh_public_key, "ssh-ed25519 ")
    error_message = "ssh_public_key must be an ssh-ed25519 public key line."
  }
}
