# CALDERA — Tech Stack

<p>
  <img alt="Kubernetes" src="https://img.shields.io/badge/Kubernetes-v1.36.1%20(kind%20v0.32.0)-326CE5?style=flat-square&logo=kubernetes&logoColor=white" />
  <img alt="Terraform" src="https://img.shields.io/badge/Terraform-1.17.3-844FBA?style=flat-square&logo=terraform&logoColor=white" />
  <img alt="Helm" src="https://img.shields.io/badge/Helm-4.3.3-0F1689?style=flat-square&logo=helm&logoColor=white" />
  <img alt="Argo CD" src="https://img.shields.io/badge/Argo%20CD-3.6.4-EF7B4D?style=flat-square&logo=argo&logoColor=white" />
  <img alt="KEDA" src="https://img.shields.io/badge/KEDA-2.21.1-5E4FCB?style=flat-square&logo=keda&logoColor=white" />
  <img alt="vLLM" src="https://img.shields.io/badge/vLLM-0.34.0-30A2FF?style=flat-square" />
  <img alt="Prometheus" src="https://img.shields.io/badge/Prometheus-3.16.0-E6522C?style=flat-square&logo=prometheus&logoColor=white" />
  <img alt="Grafana" src="https://img.shields.io/badge/Grafana-13.3.2-F46800?style=flat-square&logo=grafana&logoColor=white" />
  <img alt="RunPod" src="https://img.shields.io/badge/RunPod-REST%20v2%20%C2%B7%20provider%202.0.0-673AB7?style=flat-square" />
  <img alt="Python" src="https://img.shields.io/badge/Python-3.13-3776AB?style=flat-square&logo=python&logoColor=white" />
</p>

Versions are the ones actually deployed or used. "Pin" shows how each is fixed: **digest** means `@sha256:` is in the repo (first 12 hex characters shown; full values are in the files), **version** means an exact version or chart version.

## Infrastructure

| Component | Version | Pin | Notes |
|---|---|---|---|
| Docker Desktop | 29.x | version | The Docker VM had 6 CPUs and about 9.4 GB; the full stack uses about 5.5 GB of it |
| kind | v0.32.0 | version | 1 control plane + 2 workers (`kind-config.yaml`) |
| Kubernetes node image | `kindest/node:v1.36.1` | digest `3489c7674813` | Multi-arch manifest list, checked against the registry |
| kubectl | v1.36.3 | version | Client |
| Terraform | 1.17.3 | version | Local binary matches HashiCorp's official release; the runner's copy is checked against signed checksums |
| Terraform provider | `runpod/runpod` 2.0.0 | version + lock file | Constraint `~> 2.0`, exact hashes in `terraform/.terraform.lock.hcl` |
| RunPod | REST API v2 | n/a | Secure and Community Cloud; GPUs used: A100-SXM4-80GB, RTX 5000 Ada; CPU flavor `cpu3c` |
| gitleaks | 8.30.1 | version | Pre-commit hook (`gitleaks git --pre-commit --staged`) |

## Orchestration

| Component | Version | Pin | Notes |
|---|---|---|---|
| Helm | 4.3.3 (client) | version | Charts below are pinned by chart version |
| Argo CD | chart 10.20.4, app v3.6.4 | version | ClusterIP only; values in `k8s/argocd/values.yaml` |
| KEDA | chart and app 2.21.1 | digests `d09d92c0a310` (operator), `747e376b3e80` (metrics API server), `5f4b0b0f7831` (webhooks) | 2.21 fixes the critical CVE-2026-77524 (affected: 2.20.2 and earlier) |
| Placeholder app | nginx 1.31.10-alpine | digest `7fc0fb4af7bf` | Proves the GitOps loop |

## Application

| Component | Version | Pin | Notes |
|---|---|---|---|
| vLLM | `vllm/vllm-openai:v0.34.0` | digest `20fdb089454a` | Entrypoint `vllm serve`; `--tensor-parallel-size` documented for multi-GPU |
| Models | Qwen2.5-7B-Instruct (default), Qwen2.5-32B-Instruct (tensor-parallel test) | Hugging Face id | Weights 15.2 GB and 65.5 GB in safetensors |
| metric-service | Python 3.13.18, FastAPI 0.165.2, uvicorn 0.56.0, prometheus-client 0.26.0 | base digest `f0fa218d5b06`, versions in `requirements.txt` | Image `caldera-metric-service:0.2.0`, built locally |
| runpod-exporter | same base and prometheus-client 0.26.0 | base digest `f0fa218d5b06` | Image `caldera-runpod-exporter:0.1.1`, built locally |
| terraform-runner | Alpine 3.24.4 + Terraform 1.17.3 | base digest `f59abe656b69`; Terraform zips checked against `SHA256SUMS` | Image `caldera-terraform-runner:0.1.0`, built locally |

The three locally built images are loaded into `kind` with `imagePullPolicy: Never`, so they cannot be digest-pinned in the manifests until they are pushed to a registry.

## Observability

All from `kube-prometheus-stack` chart **94.5.0** (Prometheus Operator v0.95.2) in `k8s/monitoring/values.yaml`, every image pinned by digest.

| Component | Version | Digest |
|---|---|---|
| Prometheus | v3.16.0-distroless | `9764044e09eb` |
| Alertmanager | v0.35.1 | `03d4e362b994` |
| Grafana | 13.3.2-distroless | `d9425e704fa9` |
| Prometheus Operator | v0.95.2 | `7986c2afa118` |
| Config reloader | v0.95.2 | `cc74ddedad4a` |
| kube-state-metrics | v2.20.0 | `42cfe3723a5f` |
| node-exporter | v1.13.1-distroless | `dbc46b5381ae` |
| Grafana sidecar | k8s-sidecar 2.14.3 | `52d311dcedd5` |
| Grafana init (chown) | busybox 1.38.0 | `a46257e06c82` |
| Certgen (install hook) | kube-webhook-certgen 1.11.2 | `37829ee2ea96` |

Prometheus keeps 3 days or 2 GiB (3 GiB volume). Grafana has a 1 GiB `local-path` volume and runs at 0 replicas by default. The one unpinned image in the chart is a `bats` test image used only by `helm test`, which is never run.
