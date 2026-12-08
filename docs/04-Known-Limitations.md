# CALDERA — Known Limitations

## Current Limitations

### RunPod Community Cloud GPU availability is volatile

- RunPod's REST v2 catalog (`GET /v2/catalog/gpus?include=AVAILABILITY&product=POD`) reports stock in real time, and Community Cloud stock changed within minutes on Dec 8 2026. During that session the catalog showed `NONE` or `LOW` for the GPUs we targeted on Community Cloud: RTX 4090, RTX A6000, RTX A5000 (`NONE`) and RTX 5000 Ada (`LOW`). A Secure Cloud RTX A5000 pinned to CA-MTL-1 went from `LOW` to `NONE` between two checks. The Terraform provider's `runpod_gpu_types` data source does not expose availability, so the catalog endpoint has to be queried directly.
- The Phase 4c verification was completed on Secure Cloud NVIDIA A100-SXM4-80GB (US-MD-1, $2.19/hr) as a one-time fallback, because it was the best-available option at the time. Two short test runs cost about $0.35 in total.
- Community Cloud remains the intended default for real usage (`cloud = "COMMUNITY"`, default GPU `NVIDIA RTX A5000`). Check catalog availability before each apply, since a create can fail for lack of capacity.

## Planned Mitigations

TBD.
