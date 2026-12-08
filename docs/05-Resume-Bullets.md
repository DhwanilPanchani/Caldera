# CALDERA — Resume Bullets

## Draft Bullets

- Built an event-driven GPU provisioning loop on Kubernetes: a KEDA `metrics-api` ScaledObject scales a Terraform-runner Deployment from 0 to 1 and back, creating and destroying real RunPod GPU pods; verified end to end with a live vLLM workload (pod created 14.5 s after the trigger, model serving at 140 s, `preStop` `terraform destroy` removed the pod and the RunPod API confirmed 0 pods).
- Engineered a zero-public-exposure serving path for vLLM v0.34.0 on RunPod (no published ports, `127.0.0.1` bind, API-key auth returning 401 without the key and 200 with it) and verified it through RunPod's exec API with no SSH after an SSH-based approach failed; a probe of the pod's public proxy URL returned 404 while the model was serving.
- Validated multi-GPU tensor-parallel serving of Qwen2.5-32B-Instruct across 2x A100-80GB with vLLM `--tensor-parallel-size 2` (233 GiB shared memory confirmed, both workers resident at about 77 GiB per GPU, 0.92 s keyed completion) in a live test costing $0.41.
- Deployed a digest-pinned observability stack (kube-prometheus-stack 94.5.0: Prometheus, Alertmanager, Grafana) with KEDA ServiceMonitors, a custom queue-depth gauge and a read-only RunPod cost exporter whose key was verified unable to write; 26 targets scraped with 0 down and all 9 dashboard queries returning data.
- Diagnosed a Grafana 13.3.2 CPU lock-up (about 4 cores, 13 to 90 s responses) to a mandatory unified-storage mode by reading the v13.3.2 source, then contained it with a CPU limit, an on-demand scaling workflow and a persistent volume that cut restarts from 728 migrations and 61 s to 0 migrations and 15 s.
- Enforced cost and secret discipline across 6 live pod runs (about $1.10 total): a gitleaks pre-commit hook proven to block a staged AWS key through a real `git commit`, secrets confined to environment variables and Kubernetes Secrets (scanned by exact value before every commit), and every pod destroyed with the API confirming 0 remaining.

## Metrics to Capture

Every number below was measured in this project; the commit shows where the work landed.

| Metric | Value | Commit |
|---|---|---|
| KEDA activation to GPU pod created | 14.5 s (activation observed within 4.2 s) | `f6fb810` |
| Trigger to vLLM serving, Qwen2.5-7B on A100 | 140 s; keyed completion 0.28 s | `f6fb810` |
| KEDA scale-down after metric returns to 0 | 298.5 s (300 s cooldown); destroy about 1 s; 0 pods confirmed | `f6fb810` |
| CPU smoke loop (apply / readiness) | 21 s / 52 s; `preStop` destroy of a real resource | `f6fb810` |
| Tensor-parallel test, Qwen2.5-32B on 2x A100-80GB | ready in about 5 min; `/dev/shm` 233 GiB; about 77 GiB per GPU; 0.92 s completion | manual, outside the repo |
| Auth enforcement | `/v1/models` 401 without key, 200 with key | `5db3b81` |
| Public exposure probe | proxy URL 404 while vLLM was serving | `5db3b81` |
| GitOps self-heal | live replica change reverted in about 8 s; git change applied in about 3 min | `e140690`, `bd96f8e` |
| Observability coverage | 26 Prometheus targets, 0 down; 7-panel dashboard, 9 of 9 queries return data | `cce7274` |
| Read-only key check | write-scoped calls return `403 this API key does not grant pods:write` | `cce7274` |
| Grafana restart cost with persistence | 728 migrations / 61 s first start; 0 migrations / 15 s after | `c32a7f1` |
| Total live spend | about $1.10 over 6 pod runs (5 GPU, 1 CPU), each destroyed and confirmed at 0 pods | all |

### Claims to avoid

- This is a local proof of concept on a laptop `kind` cluster, with no production traffic and no load or latency benchmarking.
- Argo CD manages only a placeholder chart; KEDA, monitoring and the automation manifests are installed with Helm and `kubectl`.
- vLLM's own `/metrics` is not scraped, because the zero-exposure design leaves no network path to it.
- The Grafana root cause is only narrowed to its mandatory unified-storage subsystem; the exact internal loop was not found, and the lock-up under request bursts was contained, not fixed.
- The default committed runner config applies a CPU smoke-test overlay; the real vLLM-through-KEDA run used a one-off ConfigMap and is not a scripted path.
- Locally built images (metric-service, exporter, runner) are built from digest-pinned bases but are not yet pushed to a registry.
