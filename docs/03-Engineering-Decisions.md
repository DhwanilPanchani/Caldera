# CALDERA — Engineering Decisions

Each entry gives the situation, the choice, the reason and the evidence. Where the reasoning was inference and not a measurement, it says so.

## Decision Log

### 1. Zero public exposure, with the API key as a second layer

- **Situation:** RunPod can publish a pod's ports through an HTTP proxy URL or a public TCP mapping. vLLM's `--api-key` looked like enough protection.
- **Decision:** publish nothing (`ports = []`, with a Terraform validation that rejects any `/http` port), bind vLLM to `127.0.0.1`, and keep `VLLM_API_KEY` anyway.
- **Why:** vLLM's own docs say the key covers only the `/v1`, `/v2`, `/inference` and `/cohere` paths and warn "do not rely on `--api-key` alone". I confirmed `/invocations` answers a full completion without a key inside the pod.
- **Evidence:** `/v1/models` returned 401 without the key and 200 with it; the pod's proxy URL returned 404 from outside while vLLM was serving.

### 2. Verify through the exec API, not SSH

- **Situation:** the first design gave the pod a per-pod ephemeral SSH key through environment variables. The RunPod SSH proxy rejected it for the whole 8-minute polling window, including about 3 minutes after the pod's container had started, even though the key was present in the pod's environment.
- **Decision:** drop SSH entirely and verify with RunPod's `POST /v2/pods/{id}/exec`, which needs no key, public IP or exposed port. The SSH scaffolding was removed from Terraform.
- **Why:** RunPod's docs tie proxy SSH to account-level keys provisioned with `start_ssh`. The Terraform resource for those keys replaces the whole account key set, and a tunnel would have needed a public TCP port and an `sshd` inside a vLLM image that has none. The exec API gives the same checks with a smaller attack surface.
- **Cost of the choice:** exec runs one command at a time (25 s maximum, 1 MiB of output) and needs a key with write scope, so it cannot carry a port-forward.

### 3. KEDA mechanism: a ScaledObject on a Deployment, not a Job

- **Decision:** a `ScaledObject` scales a long-lived `terraform-runner` Deployment between 0 and 1.
- **Why:** the runner has to stay alive while the pod exists, and the scale-down is the destroy signal: KEDA removes the runner and its `preStop` hook runs `terraform destroy`. A run-to-completion Job would finish after `apply` and would have no "demand ended" moment to hang the destroy on. This is my reasoning for the design; I did not build a Job-based version to compare.
- **Trigger:** the `metrics-api` scaler over plain in-cluster HTTP, with `activationTargetValue: 0` so any value above zero scales up from zero. No `TriggerAuthentication` and no TLS settings were used, which also avoided the TLS code paths a reported KEDA denial-of-service involved (I could not find that issue in KEDA's published advisories, so I treated it as unconfirmed).
- **Tuning:** `cooldownPeriod` 300 s to avoid flapping, at the price of about 5 minutes of billed pod time after demand ends.

### 4. Make the runner crash-safe so it cannot orphan a billed pod

- **Decision:** Terraform state lives on a PVC, not in the container; `preStop` runs `terraform destroy` with a 120 s lock timeout so an in-flight apply finishes first; a SIGTERM handler repeats the destroy; the pod gets a 180 s grace period; and on a failed apply the runner cleans up and idles without a retry loop.
- **Why:** with state in an `emptyDir`, a crashed or evicted runner would lose track of a running pod and keep billing it. The no-retry rule stops a capacity error from hammering the RunPod API.
- **Evidence:** the `preStop` hook ran `terraform destroy` against a real resource (1 destroyed in about 1 s), and the repeat in the SIGTERM handler was a clean no-op. The first live attempt failed on capacity and created nothing.

### 5. One committed config plus a smoke-test overlay

- **Decision:** the committed `terraform/` describes the real workload. Tests of the automation use Terraform's override-file mechanism (`terraform-runner/smoke_override.tf`) to swap in a 2 vCPU CPU pod, instead of editing the committed config. `scripts/sync-terraform-configmap.sh` publishes the config and refuses to run if `terraform/` has uncommitted changes.
- **Why:** it separates "does the automation work" from "is GPU capacity available", and keeps what runs in the cluster traceable to a commit. Running the real vLLM workload through KEDA was a deliberate one-off that bypassed the script's check and is documented as such.

### 6. Community versus Secure Cloud

- **Situation:** Community Cloud is far cheaper (RTX A5000 $0.16/hr, A6000 $0.33, 4090 $0.34, RTX 5000 Ada $0.49) than Secure Cloud (A100-SXM4-80GB $2.19), and it is the intended default. But the catalog's real-time availability field showed `NONE` or `LOW` for every Community GPU I targeted, and the Terraform provider's data source does not expose that field.
- **Decision:** keep Community as the committed default, query the catalog's `include=AVAILABILITY` endpoint before any apply, and use a Secure Cloud A100 in `US-MD-1` (the best availability at the time, `MEDIUM`) as a deliberate, costed one-time fallback for the live verifications.
- **Why:** a pod create can fail on capacity even when the catalog shows stock, so availability is a signal, not a guarantee. The automation smoke test moved to a CPU pod (Secure-only, `HIGH` availability, about $0.06/hr) so it no longer depends on GPU stock.
- **Evidence:** total live spend came to about $1.10 across six pod runs.

### 7. Observability: `kube-prometheus-stack`, no OpenTelemetry Collector

- **Decision:** one chart pinned at 94.5.0, with every image pinned by digest; no OpenTelemetry Collector.
- **Why:** the chart already bundles Prometheus, Alertmanager, Grafana, the Operator and the exporters at the latest upstream stable versions, and KEDA's chart has built-in ServiceMonitor toggles that the Operator consumes. Nothing in scope needed logs or traces.
- **kind-specific choices:** disable the etcd, scheduler, controller-manager and kube-proxy targets (kind binds them to localhost, so they would read "down" forever) together with their alert rules; make `monitoring` a `privileged` namespace because node-exporter needs host access, while `caldera-automation` stays `restricted`.
- **Mute, don't delete:** `NodeClockNotSynchronising` fires because the kind nodes share one Docker VM clock that reports "not synchronised". It is inhibited by an always-firing `Watchdog` rule, so it stays visible as inhibited instead of being removed.
- **Cost visibility:** a separate read-only exporter reports pod count and $/hr, using a key that returns `403` on write-scoped calls.

### 8. Grafana runs on demand, with a persistent volume

- **Situation:** Grafana 13.3.2 pinned about 4 CPU cores with 13 to 90 second responses and failing readiness probes. The pod, datasource and dashboard provisioning were all healthy; Grafana's own internal dashboard API was timing out. Its v13.3.2 source forces dashboards, folders and playlists onto a mandatory unified storage mode (`// Only Mode5!`) and force-enables search, and the `kubernetesDashboards` toggle no longer exists. I never found the exact internal loop.
- **Decision:** run Grafana at 0 replicas by default, scale it up on demand, give it a 1 GiB persistent volume, cap it at 1 CPU core with a 5 s readiness timeout, and use Prometheus's own UI day to day.
- **Why:** a CPU cap alone contained the problem but did not cure it, since it returns under request bursts. The volume makes on-demand starts cheap: the first start ran 728 database migrations and took 61 s, the next ran none and took 15 s.
- **Not tried:** the two undocumented off-switches found in the source, and an older Grafana 12 release. Both are risky for different reasons (dashboards may be unsupported outside unified storage; older releases carry known vulnerabilities).

### 9. Pin everything, and say where pinning stops

- **Decision:** pin upstream images, base images and tool releases by digest or version, and verify the Terraform binary in the runner against HashiCorp's signed checksums.
- **Honest limit:** the three locally built images cannot be digest-pinned in the manifests because they are not in a registry, and the Terraform runner's `apk` packages are pinned only by the Alpine release.

### 10. Size from measured numbers, including the ones that said no

- **Decision:** disk of 50 GB for the 7B model (15.2 GB of weights) and 120 GB for the 32B model (65.5 GB), and Qwen2.5-32B for the multi-GPU test.
- **Why 32B:** two A100-80GB cards give 160 GB of VRAM, about 144 GB usable at vLLM's default utilization of 0.9. The 70B-class bf16 weights (Qwen2.5-72B is 145.4 GB, Llama-3.1-70B is 141.1 GB) leave no room for the KV cache, so a 70B test would have failed for a predictable reason. The VRAM arithmetic is mine, not a vLLM statement.

## Trade-offs

| Choice | Gained | Gave up |
|---|---|---|
| No published ports | Nothing to attack from outside | Cannot scrape vLLM's `/metrics` or tunnel with `ssh -L` |
| Exec API verification | No SSH keys, no public IP | One short command at a time; needs a write-scoped key |
| 300 s KEDA cooldown | No flapping between runs | About 5 minutes of billed time per run (about $0.18 on an A100) |
| Runner state on a PVC | A crashed runner cannot orphan a pod | Terraform state, which holds the vLLM key in cleartext, persists on a cluster volume |
| Community as default | Cheapest GPUs | Frequently no stock; creates can fail |
| Grafana off by default | No CPU lock-ups | Dashboards are not always one click away |
| Digest pinning | Reproducible, auditable images | Local images cannot be pinned until a registry exists |
| CPU smoke overlay as the committed default | Loop testable without GPU capacity | The real vLLM path is a manual, unscripted step |

## Rejected Alternatives

- **Per-pod SSH keys through environment variables.** Rejected after the SSH proxy refused the key (decision 2).
- **Account-level SSH key management through Terraform.** The resource replaces every key on the account, which would have deleted the existing ones.
- **Exposing port 22 and installing `sshd` at boot.** Would add a public key-only SSH port, depend on Community Cloud offering public IPs, and rely on an unverified entrypoint override. Not pursued.
- **Exposing vLLM through RunPod's HTTP proxy with the API key as the only protection.** Rejected because the key does not cover every vLLM endpoint.
- **A KEDA `ScaledJob`.** A run-to-completion Job has no natural scale-down moment to trigger the destroy (decision 3).
- **TLS-based KEDA authentication.** Not needed for a plain in-cluster signal, and it avoided TLS code paths.
- **Assembling Prometheus, Grafana and Alertmanager from separate charts.** The standalone Grafana chart also shipped Grafana 12.3.1, older than the bundled 13.3.2.
- **An OpenTelemetry Collector.** No logs or traces were in scope.
- **Disabling Grafana's unified storage with undocumented settings, or downgrading to Grafana 12.** See decision 8.
- **A 70B model on two A100-80GB cards.** Does not fit with KV cache headroom (decision 10).
