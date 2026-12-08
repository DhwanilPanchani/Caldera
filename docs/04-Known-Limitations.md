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

## Planned Mitigations

TBD.
