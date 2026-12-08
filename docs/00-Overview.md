# CALDERA — Overview

## Purpose

Caldera is a local-first proof of concept for running LLM inference on rented GPUs without leaving anything running or exposed. A queue-depth signal inside a local Kubernetes (`kind`) cluster drives KEDA, which starts a Terraform runner, which creates a real RunPod GPU pod running vLLM. When demand ends, KEDA scales the runner back to zero and the runner destroys the pod.

The project exists to answer three practical questions with evidence instead of assumption:

- **Can GPU capacity be fully demand-driven?** GPU time is billed by the second, so the interesting design is one where a GPU exists only while there is work, and where teardown is automatic and verified.
- **Can a rented inference endpoint be reached safely?** The answer here is a pod with no published ports, a loopback-only server bind and API-key auth, reached only through RunPod's exec API.
- **Can all of it be built and verified cheaply and reproducibly?** Everything is pinned, scripted from files in this repo, and was checked against live pods for about $1.10 in total.

## Goals

- Automate the full loop from demand signal to a serving GPU pod and back to nothing, using KEDA and Terraform.
- Keep the vLLM endpoint off the public internet: no HTTP proxy URL, no TCP port mapping, no SSH.
- Pin upstream images, base images and tools by digest or version, and verify tool releases against vendor checksums and signatures where available.
- Keep secrets out of git: environment variables and Kubernetes Secrets only, a gitleaks pre-commit hook, and an exact-value secret scan before commits.
- Make cost and state observable: Prometheus metrics for the loop and a read-only RunPod cost exporter.
- Verify every claim with a live run and record the real numbers, including the failures.

## Non-Goals

- **Production serving.** There is no production traffic, load testing or latency benchmarking. Single-request timings are smoke-test numbers.
- **High availability or multi-tenancy.** One local cluster, one runner, a `maxReplicaCount` of 1, and an unauthenticated in-cluster signal service.
- **A CI/CD or registry pipeline.** The three locally built images are built from digest-pinned bases and loaded into `kind`; they are not pushed to a registry.
- **Full GitOps.** Argo CD manages only a placeholder chart that proves the loop. KEDA, monitoring and the automation manifests are installed with Helm and `kubectl` from values files in the repo.
- **Scraping vLLM's own metrics.** The zero-exposure design leaves no network path from the cluster to the pod.
- **The originally sketched `agent/` and `cordon-gate/` components.** Those folders, and `observability/`, are empty scaffold placeholders from Phase 1. The "security-gated" part of the tagline is realised by the controls above, not by a separate gate service. Observability lives under `k8s/monitoring/`.

## Phase Roadmap

| Phase | What was built | Outcome | Commit |
|---|---|---|---|
| 1 | Folder scaffold, 3-node `kind` cluster pinned by digest, `.gitignore`, gitleaks hook | A real `git commit` of a fake AWS key was blocked | `7238138` |
| 2 | Argo CD 10.20.4, a digest-pinned nginx placeholder chart, an `Application` with self-heal and no prune | Self-heal reverted a live change in about 8 s; a pushed change reached the cluster in about 3 min | `e140690`, `bd96f8e` |
| 3 | Terraform module for a RunPod pod (provider `runpod/runpod` 2.0.0) | Validated with `terraform plan` only, written from the provider's schema | `42f5d10` |
| 4 | vLLM v0.34.0 with zero public exposure, API-key auth, exec-API verification | 401 without key, 200 with key, proxy URL 404, pod destroyed and 0 pods confirmed | `82113d0`, `5db3b81` |
| 5 | KEDA 2.21.1, metric service, Terraform runner image, ScaledObject | Real vLLM provisioned and destroyed through KEDA; manual 2x A100 tensor-parallel test | `f6fb810` |
| 6 | kube-prometheus-stack, KEDA and app metrics, read-only cost exporter, Grafana workaround | 26 targets up, 9 of 9 dashboard queries return data, Grafana lock-up diagnosed | `cce7274`, `c32a7f1` |
| 7 | README, resume bullets, and these docs | Documentation complete | `36746b3` and later |

Details of what was proven in each phase are in the [README build log](../README.md#build-log), and the judgment calls behind them are in [03-Engineering-Decisions.md](03-Engineering-Decisions.md).
