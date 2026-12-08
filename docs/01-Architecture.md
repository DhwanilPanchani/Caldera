# CALDERA — Architecture

## System Context

Caldera spans three places: a local `kind` cluster that holds all the control logic, the RunPod API that creates and destroys GPU pods, and the pod itself, which runs vLLM and has no public ports.

```mermaid
flowchart LR
  subgraph kind["kind cluster (local)"]
    direction LR
    MS["metric-service<br/>GET /metric, POST /metric/n"] -->|"metrics-api poll over plain HTTP"| KEDA["KEDA ScaledObject<br/>min 0, max 1, cooldown 300s"]
    KEDA -->|"scale 0 to 1 and back"| TR["terraform-runner<br/>init + apply on start<br/>destroy in preStop"]
    TR --> TF["Terraform 1.17.3<br/>runpod provider 2.0.0"]
    EXP["runpod-exporter<br/>read-only key, GET only"]
    PROM["Prometheus<br/>3 day retention"] --> GRAF["Grafana<br/>scaled up on demand"]
    PROM -.->|"scrapes"| MS
    PROM -.->|"scrapes"| KEDA
    PROM -.->|"scrapes"| EXP
    ARGO["Argo CD"] -->|"syncs"| APP["placeholder chart"]
  end
  GIT["GitHub repo"] -->|"watched"| ARGO
  TF -->|"REST v2: create and destroy"| API["RunPod API"]
  EXP -->|"GET /v2/pods"| API
  subgraph runpod["RunPod, no public ports"]
    direction TB
    POD["GPU pod"] --> VLLM["vLLM v0.34.0<br/>127.0.0.1:8000 + API key"]
  end
  API --> POD
  API -.->|"exec API for verification, no SSH"| VLLM
```

Three flows run through this picture: the **provisioning loop** (solid arrows from `metric-service` to the pod), the **GitOps path** (`GitHub repo` to Argo CD to the placeholder chart) and the **observability path** (dotted scrape arrows into Prometheus, then Grafana). The dotted line from the RunPod API to vLLM is how verification reaches the pod without SSH or a public port.

## Components

| Component | Where | What it does | Notes |
|---|---|---|---|
| `metric-service` | `caldera-automation` | FastAPI app with `GET /metric`, `POST /metric/{n}`, `/healthz`, `/metrics` | In-memory value that resets to 0 on restart; no authentication, ClusterIP only |
| KEDA 2.21.1 | `keda` | A `ScaledObject` with a `metrics-api` trigger scales `terraform-runner` between 0 and 1 | Polls every 15 s, `cooldownPeriod` 300 s, plain HTTP, no `TriggerAuthentication` |
| `terraform-runner` | `caldera-automation` | Copies the config from a ConfigMap, runs `terraform init` and `apply` on start, `terraform destroy` in `preStop` and on SIGTERM | State on a PVC; readiness passes when state lists `runpod_pod.this`; 180 s grace period |
| `terraform/` | ConfigMap `terraform-config` | One `runpod_pod` resource with an exposure guard on `ports` | Published by `scripts/sync-terraform-configmap.sh`, which refuses uncommitted changes |
| Smoke overlay | `terraform-runner/smoke_override.tf` | Terraform override file that swaps the workload for a 2 vCPU CPU pod running `sleep 600` | The committed default; keeps the loop testable without GPU capacity |
| RunPod pod | RunPod | The actual workload: vLLM v0.34.0 serving Qwen2.5-7B-Instruct by default | No published ports, bound to `127.0.0.1:8000`, `VLLM_API_KEY` set |
| `runpod-exporter` | `caldera-automation` | Polls `GET /v2/pods` every 30 s and exposes pod count and hourly cost gauges | Read-only key; reads only the first page of results |
| Prometheus, Alertmanager, node-exporter, kube-state-metrics | `monitoring` | Metrics storage, alerting and cluster metrics | kube-prometheus-stack 94.5.0, 3 day / 2 GiB retention on a 3 GiB volume |
| Grafana 13.3.2 | `monitoring` | 7-panel "Caldera automation" dashboard | Replicas 0 by default; see the Grafana decision in [03-Engineering-Decisions.md](03-Engineering-Decisions.md) |
| Argo CD 10.20.4 | `argocd` | Syncs `helm-charts/placeholder` from `main` | Self-heal on, prune off; the only GitOps-managed workload |

## Data Flow

**Scale-up (metric above 0).** Measured on the real vLLM run through KEDA on a Secure A100:

1. A client sets the signal: `POST /metric/1` on `metric-service`.
2. KEDA polls the value, marks the ScaledObject active and scales `terraform-runner` to 1 (observed within 4.2 s).
3. The runner starts, copies the ConfigMap into a writable directory, and runs `terraform init` and `apply`.
4. Terraform calls the RunPod REST API; the pod exists 14.5 s after the trigger. The runner's readiness probe passes at 45 s.
5. vLLM downloads and loads the model inside the pod and starts answering on `127.0.0.1:8000` (140 s after the trigger).

**Scale-down (metric back to 0).**

1. `POST /metric/0`. KEDA marks the scaler inactive within seconds but waits out the 300 s cooldown.
2. KEDA scales the runner to 0 (298.5 s). The kubelet runs the `preStop` hook, `terraform destroy` against the state on the PVC, which removed the pod in about 1 s.
3. A SIGTERM handler runs the destroy again as a no-op safety net.
4. The RunPod API then showed 0 pods.

**Failure behaviour.** If `init` or `apply` fails, for example on a capacity error, the runner attempts a destroy of any partial resources and then idles without retrying. The first live attempt failed this way on an RTX A5000 and created nothing.

**GitOps path.** A commit to `main` is polled by Argo CD (default interval, about 3 minutes observed) and applied to the placeholder chart. Self-heal reverts manual changes to that chart in seconds.

**Observability path.** Prometheus scrapes KEDA's operator and metrics server, `metric-service` (`caldera_queue_depth`), `runpod-exporter` (`runpod_pod_count`, `runpod_cost_per_hour_usd`), kube-state-metrics and node-exporter. Grafana reads from Prometheus when it is scaled up. vLLM's own `/metrics` is not scraped.

## Security Boundaries

- **No public path to vLLM.** `ports = []` is enforced by a Terraform validation that rejects any `/http` port, vLLM binds to `127.0.0.1`, and the RunPod proxy URL for the pod returned 404 from outside while the model was serving.
- **Authentication is a second layer, not the first.** `VLLM_API_KEY` returns 401 on `/v1` without the key. vLLM's `--api-key` does not cover every endpoint (notably `/invocations`), which is why the closed network path is the primary control. See [04-Known-Limitations.md](04-Known-Limitations.md).
- **Verification uses RunPod's exec API, not SSH.** It needs no SSH key, public IP or exposed port, and runs one command at a time (25 s maximum) with the key's `pods:write` scope.
- **Secrets stay out of git and out of images.** Credentials live in Kubernetes Secrets and environment variables. The runner receives `RUNPOD_API_KEY` and the vLLM key from `runpod-credentials`; the exporter receives only a separate read-only key from `runpod-readonly-credentials`, which returns `403` on any write-scoped call.
- **Namespace Pod Security.** `caldera-automation` enforces `restricted` (non-root, read-only root filesystem, dropped capabilities, no service-account token). `monitoring` is `privileged` because node-exporter needs host access.
- **Trust inside the cluster.** `metric-service` and the Prometheus and Grafana services are ClusterIP only and reached by `kubectl port-forward`. `metric-service` has no authentication, so any workload in the cluster can change the signal and trigger a billed pod, and no NetworkPolicy is defined.
- **Supply chain.** Upstream images and base images are pinned by digest. The Terraform binary inside the runner is checked against HashiCorp's SHA256SUMS, whose GPG signature was verified.
