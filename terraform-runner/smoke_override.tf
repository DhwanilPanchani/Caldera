# Smoke-test overlay (Phase 5c): merged over the committed terraform/ config by
# Terraform's override-file rules. Replaces the GPU/vLLM workload with a tiny CPU-only
# pod (CPU pods exist only on Secure Cloud) running a sleeping container, so the
# KEDA -> Terraform plumbing can be tested without GPU capacity. No secrets are sent to
# the pod. Image comes from TF_VAR_image and pod name from TF_VAR_pod_name (Deployment).
resource "runpod_pod" "this" {
  gpu_type_id     = null
  gpu_count       = null
  cpu_type_id     = "cpu3c"
  vcpu_count      = 2
  cloud           = "SECURE"
  data_center_ids = ["EU-RO-1"]
  disk            = 20 # cpu3c allows at most 10 GB of container disk per vCPU
  args            = "sleep 600"
  env             = {}
}
