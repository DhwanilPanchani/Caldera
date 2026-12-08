<p align="center">
  <img src="https://capsule-render.vercel.app/api?type=waving&color=gradient&customColorList=6,11,20&height=240&section=header&text=CALDERA&fontSize=76&fontAlignY=36&desc=Event-driven%20GPU%20inference%20on%20Kubernetes&descSize=20&descAlignY=58&animation=fadeIn" alt="CALDERA banner" />
</p>

<p align="center">
  <a href="https://github.com/DhwanilPanchani/Caldera">
    <img src="https://readme-typing-svg.demolab.com?font=Fira+Code&weight=500&size=20&pause=1100&color=7AA2F7&center=true&vCenter=true&width=760&lines=Kubernetes-native+LLM+inference%2C+GPU-aware+and+security-gated;KEDA+scales+a+Terraform+runner+from+0+to+1+and+back;Real+GPU+pods+created+and+destroyed+on+demand;Zero+public+exposure%3A+no+ports%2C+no+SSH%2C+keyed+auth;Every+live+run+torn+down+and+API-verified+at+0+pods" alt="Typing tagline" />
  </a>
</p>

<p align="center">
  <img alt="Status" src="https://img.shields.io/badge/status-all%206%20phases%20complete-2ea44f?style=flat-square" />
  <img alt="Live spend" src="https://img.shields.io/badge/live%20GPU%20spend-~%241.10%20total-1f6feb?style=flat-square" />
  <img alt="Secret scanning" src="https://img.shields.io/badge/secret%20scanning-gitleaks%20pre--commit-orange?style=flat-square" />
</p>

<p align="center">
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

---

## What this is

**Caldera** is a Kubernetes-native, GPU-aware, security-gated LLM inference platform, built as a local-first proof of concept. A local `kind` cluster watches a queue-depth signal; when it goes above zero, **KEDA** scales a **Terraform runner** from 0 to 1, which creates a real **RunPod GPU pod** running **vLLM**. When the signal drops and a cooldown passes, KEDA scales the runner back to 0 and its `preStop` hook runs `terraform destroy`, removing the pod. Nothing is left running between tests.

The design priorities, each proven with a live run rather than assumed:

- **Autonomous and ephemeral.** GPU capacity exists only while there is work, and every live run was torn down and confirmed at **0 pods** through the RunPod API.
- **Zero public exposure.** The vLLM pod publishes no ports, binds to `127.0.0.1`, requires an API key, and is verified over RunPod's exec API, with no SSH.
- **Reproducible and pinned.** Upstream images, base images and tool releases are pinned by digest or version. Locally built images are built from digest-pinned bases.
- **Observable and cost-aware.** Prometheus scrapes KEDA, the app and a read-only RunPod cost exporter, so "is anything billing right now" is a query.

## Measured results at a glance

| Check | Result |
|---|---|
| KEDA trigger to a running GPU pod | pod created **14.5 s** after the metric went above 0 |
| vLLM serving after trigger (Qwen2.5-7B, A100) | **140 s**, then a keyed chat completion in 0.28 s |
| Scale-down and teardown | KEDA scaled to 0 at **298.5 s** (300 s cooldown); `terraform destroy` removed the pod in about 1 s; RunPod confirmed **0 pods** |
| Multi-GPU tensor parallelism | Qwen2.5-32B across **2x A100-80GB**, ready in about 5 min, keyed chat in 0.92 s |
| Auth | `/v1/models` returns **401 without** the key and **200 with** it |
| Public exposure | RunPod's HTTP proxy URL for the pod returned **404** while vLLM was serving |
| Observability | **26 Prometheus targets, 0 down**; all 9 dashboard queries returned data |
| Total live spend | about **$1.10** across 6 pod runs ([breakdown](#what-it-cost)) |

## Architecture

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

Argo CD manages only the placeholder chart used to prove the GitOps loop. KEDA, the monitoring stack and the automation manifests are installed with Helm and `kubectl` from values files in this repo. vLLM's own `/metrics` is deliberately not scraped, because the zero-exposure design leaves no network path to it.

## Build log

Six phases, each verified with real output. Expand any phase for what was built and what was proven.

<details>
<summary><b>Phase 1 — Local scaffolding and secret hygiene</b></summary>

- A 3-node `kind` cluster (1 control plane, 2 workers) with the node image pinned by digest: `kindest/node:v1.36.1@sha256:3489c767…`, checked against the registry.
- Secrets never touch git: `.gitignore` covers env files, Terraform state and keys, and a **gitleaks 8.30.1 pre-commit hook** scans every commit.
- **Proof:** a real `git commit` of a staged fake AWS key was blocked (exit 1) with no commit created.

</details>

<details>
<summary><b>Phase 2 — GitOps with Argo CD</b></summary>

- Argo CD chart 10.20.4 (app v3.6.4), ClusterIP only, plus a placeholder nginx chart pinned by digest and an `Application` with automated sync, **self-heal on, prune off**.
- **Proof of self-heal:** scaling the live Deployment from 1 to 3 replicas was reverted by Argo CD in about 8 seconds.
- **Proof of the git loop:** a label change pushed to GitHub reached the live Deployment in about 3 minutes with no `kubectl apply`, and the Application stayed Synced and Healthy.

</details>

<details>
<summary><b>Phase 3 — Terraform for a RunPod GPU pod (plan only)</b></summary>

- A Terraform module on the **`runpod/runpod` provider 2.0.0**, written from the provider's own schema docs. I confirmed the namespace is the official one: three providers on the registry are named "runpod".
- The RunPod API key is read from an environment variable only, never from a file Terraform writes. The lock file is committed.
- Validated with `terraform plan`, never applied in this phase.

</details>

<details>
<summary><b>Phase 4 — vLLM with zero public exposure</b></summary>

- vLLM v0.34.0 (`vllm-openai`, digest-pinned) serving **Qwen2.5-7B-Instruct**, with no exposed ports (`ports = []`), a `127.0.0.1` bind and a separate vLLM API key held in a sensitive variable.
- **An SSH dead end, then a pivot.** The ephemeral-key SSH proxy rejected the key (RunPod's docs tie proxy SSH to account-level keys provisioned with `start_ssh`, which I did not want to register permanently). Instead I switched verification to RunPod's **exec API**, which needs no SSH key, public IP or exposed port, and removed the SSH scaffolding. (The Phase 4b commit message predates this pivot.)
- **Proof of keyed auth:** `/v1/models` returned 401 without the key and 200 with it, and a keyed chat completion returned a real generation.
- **Proof of zero exposure:** the pod's HTTP proxy URL returned 404 from outside while vLLM was serving. vLLM's `--api-key` does not cover every endpoint (`/invocations` answered without a key inside the pod, a gap vLLM documents), so the closed network path is the real protection, with the key as a second layer.
- **One observation I could not explain:** RunPod's runtime view lists an internal HTTP mapping (private port 19123 on a `100.65.x.x` address) on every pod even with `ports = []`. vLLM was not reachable through it.
- **Availability research:** Community Cloud GPU stock was volatile, so I found RunPod's `include=AVAILABILITY` catalog endpoint, which the provider's data source does not expose, and used a Secure Cloud A100 as a one-time fallback.

</details>

<details>
<summary><b>Phase 5 — KEDA-driven autonomous provisioning</b></summary>

- **KEDA 2.21.1**, digest-pinned after checking its advisories (the critical CVE-2026-77524 is fixed in 2.21), with a `metrics-api` trigger over plain HTTP and no `TriggerAuthentication`.
- A FastAPI **metric-service** for the signal, and a **terraform-runner** image: Terraform 1.17.3 checked against HashiCorp's checksums and GPG signature. It runs `init` and `apply` on start and `destroy` in a `preStop` hook, with state on a persistent volume so a crashed container cannot orphan a billed pod. It runs under Pod Security `restricted`.
- **The first live attempt failed on capacity**, reported plainly and not retried blindly. A CPU-only smoke pod (about $0.06/hr) then proved the plumbing without GPU capacity.
- **Proof, real vLLM through the loop on a Secure A100:** pod created 14.5 s after the trigger, vLLM serving at 140 s, keyed completion in 0.28 s, KEDA scale-down at 298.5 s, `terraform destroy` against the real resource, RunPod at **0 pods**, about $0.26.
- **Manual one-off, outside the repo:** Qwen2.5-32B-Instruct across **2x A100-80GB** with `--tensor-parallel-size 2`. `/dev/shm` was 233 GiB (a concern I checked first), both tensor-parallel workers were running with about 77 GiB (79,039 MiB) resident on each GPU, a keyed completion took 0.92 s, and the run cost about $0.41.

</details>

<details>
<summary><b>Phase 6 — Observability, and a Grafana bug worth telling</b></summary>

- **kube-prometheus-stack 94.5.0** with Prometheus v3.16.0, Alertmanager v0.35.1 and Grafana 13.3.2 all pinned by digest, in a `privileged` namespace (node-exporter needs host access) while the automation namespace stays `restricted`. The four control-plane scrape targets that kind binds to localhost are disabled, so they are absent and not "down".
- KEDA ServiceMonitors, a `/metrics` queue-depth gauge on the metric-service, and a **read-only RunPod cost exporter** (pod count and $/hr). Its API key is read-only: write calls return `403 this API key does not grant pods:write`.
- **Proof:** 26 targets up and 0 down, a 7-panel dashboard where all 9 queries return data through Grafana, and a pause-and-set test showing the queue-depth gauge move from 0 to 3 and back with KEDA held at zero replicas. A known-noisy `NodeClockNotSynchronising` alert (a shared Docker VM clock) is inhibited by a Watchdog rule.
- **The Grafana bug.** Grafana 13.3.2 pinned **about 4 CPU cores** with 13 to 90 second responses and failing readiness probes. I traced it layer by layer: the pod, datasource and dashboard provisioning were all fine, and Grafana's own internal dashboard API was timing out. Reading the v13.3.2 source showed dashboards, folders and playlists forced onto a mandatory "unified storage" mode (`// Only Mode5!`) with search force-enabled, and no documented way to turn it off. A 1-core CPU limit contained but did not cure it (it recurs under request bursts). I did not find the exact internal loop. **Workaround:** Grafana runs at 0 replicas by default with a persistent volume, so on-demand starts drop from 728 migrations and 61 s to **0 migrations and 15 s**, and Prometheus's own UI is the daily interface. Details in [Known Limitations](docs/04-Known-Limitations.md).

</details>

## Quick start

**Prerequisites:** Docker Desktop (this was built on 6 CPUs and about 9.4 GB for the Docker VM), `kind` v0.32, `kubectl`, Helm 4, Terraform 1.17 (HashiCorp tap), `gitleaks`, and a RunPod account with credit and two API keys: one for Terraform and a read-only (`pods:read`) key for the exporter.

```bash
# 1. Cluster (3 nodes, node image pinned by digest)
kind create cluster --name caldera --config kind-config.yaml

# 2. Monitoring first (it provides the ServiceMonitor CRDs the other charts use)
kubectl apply -f k8s/monitoring/namespace.yaml
kubectl -n monitoring create secret generic grafana-admin \
  --from-literal=admin-user=admin --from-literal=admin-password="$(openssl rand -base64 24)"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install monitoring prometheus-community/kube-prometheus-stack --version 94.5.0 \
  -n monitoring -f k8s/monitoring/values.yaml          # no --wait: Grafana's PVC stays Pending at 0 replicas

# 3. KEDA and Argo CD
helm repo add kedacore https://kedacore.github.io/charts
helm install keda kedacore/keda --version 2.21.1 -n keda --create-namespace -f k8s/keda/values.yaml
helm repo add argo https://argoproj.github.io/argo-helm
helm install argocd argo/argo-cd --version 10.20.4 -n argocd --create-namespace -f k8s/argocd/values.yaml
kubectl apply -f k8s/argocd/placeholder-app.yaml       # proves the GitOps loop

# 4. Credentials (values come from your shell, never from files in this repo)
kubectl apply -f k8s/caldera-automation/namespace.yaml
kubectl -n caldera-automation create secret generic runpod-credentials \
  --from-literal=RUNPOD_API_KEY="$RUNPOD_API_KEY" --from-literal=TF_VAR_vllm_api_key="$TF_VAR_vllm_api_key"
kubectl -n caldera-automation create secret generic runpod-readonly-credentials \
  --from-literal=RUNPOD_API_KEY_READONLY="$RUNPOD_API_KEY_READONLY"

# 5. Build the three local images and load them into kind
docker build -t caldera-metric-service:0.2.0   metric-service
docker build -t caldera-runpod-exporter:0.1.1  runpod-exporter
docker build -t caldera-terraform-runner:0.1.0 terraform-runner
kind load docker-image caldera-metric-service:0.2.0 caldera-runpod-exporter:0.1.1 \
  caldera-terraform-runner:0.1.0 --name caldera

# 6. Publish the Terraform config to the runner and deploy (the script refuses uncommitted terraform/ changes)
./scripts/sync-terraform-configmap.sh
kubectl apply -f k8s/caldera-automation/
```

**Run the KEDA to Terraform loop.** This creates a real, billed RunPod pod. As committed, the runner applies the Terraform config plus a small **CPU smoke-test overlay** (`terraform-runner/smoke_override.tf`, a 2 vCPU `cpu3c` pod at about $0.06/hr), which proves the whole loop without GPU capacity.

```bash
kubectl -n caldera-automation port-forward svc/metric-service 8080:80 &
curl -X POST localhost:8080/metric/1     # KEDA scales the runner 0 -> 1; Terraform creates the pod
kubectl -n caldera-automation get deploy,pods -w
curl -X POST localhost:8080/metric/0     # after the 300 s cooldown KEDA scales to 0; preStop destroys the pod
```

The real vLLM runs were done by publishing a one-off ConfigMap from the committed `terraform/` with only the GPU, cloud and data-center defaults overridden and the smoke overlay and its two environment variables removed. That is not yet a scripted path.

**View metrics**

```bash
# Prometheus: the day-to-day interface
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
#   try: keda_scaler_active, caldera_queue_depth, runpod_pod_count, runpod_cost_per_hour_usd

# Grafana: off by default (see Known Limitations); scale it up when you want it
kubectl -n monitoring scale deploy/monitoring-grafana --replicas=1
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl -n monitoring scale deploy/monitoring-grafana --replicas=0     # when you are done
```

**Optional: the secret-scanning hook.** Git hooks are not versioned, so install it once: create `.git/hooks/pre-commit` with the two lines `#!/bin/sh` and `exec gitleaks git --pre-commit --staged --redact -v`, then `chmod +x` it.

**Tear down:** `kind delete cluster --name caldera`. Check the account is clean with the `runpod_pod_count` metric or the RunPod console.

## What it cost

Real spend, estimated from each pod's lifetime times its hourly rate (RunPod's own billing may round differently). Every run was destroyed and checked at 0 pods.

| Run | Hardware | Duration | Cost |
|---|---|---|---|
| Phase 4, SSH attempt (failed, pivoted) | RTX 5000 Ada, Community, $0.49/hr | 9 min 48 s | $0.08 |
| Phase 4, exec-API verification | A100-80GB, Secure, $2.19/hr | 7 min 20 s | $0.27 |
| Phase 4, keyed chat completion | A100-80GB, Secure, $2.19/hr | 2 min 16 s | $0.08 |
| Phase 5, KEDA to Terraform smoke loop | CPU, 2 vCPU, $0.06/hr | 5 min 26 s | $0.005 |
| Phase 5, real vLLM through KEDA | A100-80GB, Secure, $2.19/hr | 7 min 9 s | $0.26 |
| Manual, tensor-parallel test | 2x A100-80GB, Secure, $4.38/hr | 5 min 35 s | $0.41 |
| **Total** | | | **about $1.10** |

One further live attempt, the first KEDA run on an RTX A5000, failed on a capacity error before any pod existed, so it cost nothing.

## Known limitations

These are written up in [docs/04-Known-Limitations.md](docs/04-Known-Limitations.md) and not repeated here:

- RunPod Community Cloud GPU availability is volatile in real time.
- Grafana 13.3.2 locks up under request bursts on a resource-constrained cluster, so it runs on demand.
- vLLM's `--api-key` does not cover every endpoint (`/invocations`), so the closed network path is the real protection.
- RunPod reports an internal port mapping (private port 19123) on every pod that I could not fully explain.
- Further security, cost and observability gaps found in a project-wide audit (for example an unauthenticated in-cluster signal service and a 5-minute billed cooldown).

The design reasoning is in [03-Engineering-Decisions.md](docs/03-Engineering-Decisions.md), and the system diagram and component table are in [01-Architecture.md](docs/01-Architecture.md).

## Repository layout

```text
kind-config.yaml          3-node cluster, node image pinned by digest
terraform/                RunPod pod module (provider 2.0.0), plan-verified and used by the runner
terraform-runner/         image: Terraform CLI + entrypoint/destroy/ready scripts + CPU smoke overlay
metric-service/           FastAPI queue-depth signal with a /metrics gauge
runpod-exporter/          read-only RunPod pod-count and cost exporter
k8s/argocd/               Argo CD values + placeholder Application
k8s/keda/                 KEDA values (digest-pinned images, Prometheus monitors)
k8s/monitoring/           kube-prometheus-stack values, namespace, Grafana dashboard
k8s/caldera-automation/   metric-service, runner, ScaledObject, exporter, ServiceMonitors
helm-charts/placeholder/  nginx chart that proves the GitOps loop
scripts/                  sync-terraform-configmap.sh
docs/                     00-Overview, 01-Architecture, 02-Tech-Stack, 03-Engineering-Decisions, 04-Known-Limitations, 05-Resume-Bullets
```

<p align="center">
  <img src="https://capsule-render.vercel.app/api?type=waving&color=gradient&customColorList=6,11,20&height=110&section=footer" alt="" />
</p>
