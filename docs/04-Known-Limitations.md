# CALDERA — Known Limitations

## Current Limitations

### RunPod Community Cloud GPU availability is volatile

- RunPod's REST v2 catalog (`GET /v2/catalog/gpus?include=AVAILABILITY&product=POD`) reports stock in real time, and Community Cloud stock changed within minutes on Dec 8 2026. During that session the catalog showed `NONE` or `LOW` for the GPUs we targeted on Community Cloud: RTX 4090, RTX A6000, RTX A5000 (`NONE`) and RTX 5000 Ada (`LOW`). A Secure Cloud RTX A5000 pinned to CA-MTL-1 went from `LOW` to `NONE` between two checks. The Terraform provider's `runpod_gpu_types` data source does not expose availability, so the catalog endpoint has to be queried directly.
- The Phase 4c verification was completed on Secure Cloud NVIDIA A100-SXM4-80GB (US-MD-1, $2.19/hr) as a one-time fallback, because it was the best-available option at the time. Two short test runs cost about $0.35 in total.
- Community Cloud remains the intended default for real usage (`cloud = "COMMUNITY"`, default GPU `NVIDIA RTX A5000`). Check catalog availability before each apply, since a create can fail for lack of capacity.

### Grafana 13.3.2 locks up under request bursts, so it runs on demand

- **Symptom:** on this resource-constrained cluster (6 CPUs / 9.4 GB Docker VM shared by three kind nodes), Grafana 13.3.2 pins CPU after start-up and again after bursts of requests: about 4 cores uncapped, and 1.0 core with a 1-core limit (about 40% of scheduler periods throttled). During lock-ups `/api/health` and dashboard calls took 13-90 s (some timed out), the readiness probe failed and the Service had no ready endpoint. At idle it is calm (median 0.04 cores over 12 minutes). The exact internal loop was not identified (the profiler port was not available).
- **Why it can't just be switched off:** in v13.3.2, `pkg/setting/setting_unified_storage.go` marks dashboards, folders, playlists, short URLs and preferences as `// Only Mode5!` (mandatory unified storage) and force-enables `enable_search`; the old `kubernetesDashboards` feature toggle no longer exists. There is no documented way to disable it. The source does contain two undocumented switches (`[grafana-apiserver] storage_type` set to something other than `unified`, and per-resource `enable_migration = false`); they were not tried and are probably unsupported for dashboards.
- **Workaround:** Grafana runs at 0 replicas by default (`grafana.replicas: 0` in `k8s/monitoring/values.yaml`), with a 1 GiB local-path volume for its database (the first start ran 728 migrations; the next start ran none and was ready in 15 s), a 1-core CPU limit and a 5 s readiness timeout. Scale it up when needed and back down afterwards: `kubectl scale -n monitoring deploy/monitoring-grafana --replicas=1` (and `--replicas=0`). Day to day, use Prometheus's own UI: `kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090`.
- **Caveats:** the volume cuts start-up cost but the request-burst lock-up was not re-tested with it, so keep scaling Grafana back down when finished. The volume binds to the first node Grafana runs on (local-path). Run `helm upgrade` on the `monitoring` release without `--wait`, because it would wait on the volume, which stays Pending while Grafana is at 0 replicas.

### vLLM's `--api-key` does not protect every endpoint (`/invocations`)

- **The gap:** vLLM's own v0.34.0 docs say `--api-key` (or `VLLM_API_KEY`) authenticates only requests under `/v1`, `/v2`, `/inference` and `/cohere`. Other endpoints are not authenticated, "most notably `/invocations`, which exposes the same inference capabilities as the `/v1` endpoints", and the docs say not to rely on the key alone. Its security guide also lists further endpoints outside the key's coverage (it names `/metrics` among its utility endpoints).
- **Observed here:** from inside the pod, `POST /invocations` with no key returned HTTP 200 and a full chat completion, while `GET /v1/models` with no key returned 401.
- **Mitigation, which is the zero-exposure design:** nothing is published (`ports = []`), vLLM binds to `127.0.0.1`, and the pod's RunPod proxy URL returned 404 from outside while vLLM was serving. The key is defence in depth, not the main control.
- **Residual risk:** anything that can run commands in the pod (the exec API with a `pods:write` key) or share its network namespace bypasses the key for `/invocations`. The Terraform validation on `ports` rejects `/http` ports only, so a TCP mapping would not be blocked. If a port is ever published, put a reverse proxy in front that allows only `/v1`.

### An unexplained RunPod port mapping (private port 19123)

- **Observed:** on every pod I inspected (RTX 5000 Ada on Community, A100 on Secure, the CPU smoke pod and the 2x A100 test), RunPod's runtime view (`GET /v2/pods/{id}`) listed a mapping such as private port **19123**, type `http`, a public port in the 60000s (60023, 60646, 60652, 60978) and an address of the form `100.65.x.x`, even though `ports = []`.
- **What I ruled out:** it does not come from the image (the `vllm-openai` v0.34.0 image config has no exposed ports, its Dockerfile has no `EXPOSE`, and 19123 is not vLLM's port 8000) and RunPod's docs describe runtime ports only as a "live port mapping". The `100.65.x.x` addresses fall in the 100.64.0.0/10 shared address range, which is not publicly routable (my inference).
- **Conclusion:** most likely RunPod's own internal plumbing. It is not confirmed by RunPod's documentation and was not pursued further.
- **What was and wasn't tested:** the public side of this mapping was never probed from outside. The outside probe covered the documented proxy URL (`https://<pod>-8000.proxy.runpod.net`), which returned 404. Nothing of ours is known to listen on 19123, and the mapping cannot be removed through Terraform.

### Other gaps found in the audit

**Security and secrets**

- `metric-service` has no authentication and is not protected by a NetworkPolicy (none is defined), so any workload in the cluster can `POST /metric/n` and cause a billed pod to be created.
- Terraform state holds the vLLM key in cleartext (`sensitive = true` only hides it in CLI output): in local state files when applied by hand, and on the runner's volume while a pod exists. Local state and backup files are gitignored and should be deleted after use.
- The gitleaks hook lives in `.git/hooks`, which is not versioned, so it has to be reinstalled in each clone.
- The provider's deprecated attributes (`machine_id`, `volume_encrypted`) read null because the API key has no GraphQL access; each apply prints a harmless warning.

**Cost and operations**

- KEDA's 300 s cooldown means each run keeps billing for about 5 minutes after demand ends (observed scale-down at 298.5 s), roughly $0.18 on an A100 at $2.19/hr.
- The committed runner config applies a CPU smoke-test overlay. The real vLLM-through-KEDA run used a one-off ConfigMap and is not a scripted path.
- If `apply` fails (for example on capacity), the runner cleans up and idles without retrying; it has to be scaled to 0 and back to retry.
- The three locally built images (`metric-service`, `runpod-exporter`, `terraform-runner`) are not in a registry, use `imagePullPolicy: Never`, and so cannot be digest-pinned in the manifests.
- Argo CD manages only the placeholder chart; KEDA, monitoring and the automation manifests are installed with Helm and `kubectl`.
- The runner uses Terraform's `-state` flag, which Terraform 1.17 reports as deprecated.

**Observability**

- vLLM's own `/metrics` is not scraped: the zero-exposure design leaves no network path to the pod, so there are no inference or GPU metrics in Prometheus.
- Alertmanager has no receivers, so alerts go nowhere. `NodeClockNotSynchronising` is inhibited because the kind nodes share one Docker VM clock that reports "not synchronised".
- Prometheus has gaps whenever the Docker VM or the laptop is down (about 9 hours between 11:14 and 20:07 UTC on Dec 8). Retention is 3 days or 2 GiB.
- The exporter reads only the first page of `GET /v2/pods`, and dashboards can briefly show duplicate series after a pod restart because the `pod` label changes.

## Planned Mitigations

Candidate improvements. None are scheduled.

- Push the three images to a registry and pin them by digest, and script the real vLLM run as a documented ConfigMap variant.
- Extend the `ports` validation to reject TCP mappings as well, and require a reverse proxy that allows only `/v1` before any port is ever published.
- Add a NetworkPolicy (after checking the cluster's network plugin enforces it) and a shared secret on `metric-service`.
- Add an Alertmanager receiver and an alert on `runpod_pod_count > 0` for longer than an expected run, using the existing cost exporter.
- Shorten the cooldown, or add a maximum-runtime guard, if the cost of idle billed minutes matters.
- Move Terraform state to an encrypted remote backend.
- Revisit Grafana when a later 13.x release fixes the lock-up, or experiment with the undocumented storage switches.
