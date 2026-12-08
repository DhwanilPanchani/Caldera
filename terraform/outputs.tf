output "pod_id" {
  description = "RunPod pod identifier."
  value       = runpod_pod.this.id
}

output "status" {
  description = "Pod lifecycle status reported by the API."
  value       = runpod_pod.this.status
}

output "data_center_id" {
  description = "Data center the scheduler placed the pod in."
  value       = runpod_pod.this.data_center_id
}

output "cost_per_hour_usd" {
  description = "Current cost in USD per hour."
  value       = runpod_pod.this.cost
}

output "port_mappings" {
  description = "Public address and port for each exposed port while the pod is running."
  value       = try(runpod_pod.this.runtime.ports, null)
}
