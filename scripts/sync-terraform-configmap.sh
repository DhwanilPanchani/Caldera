#!/bin/sh
# Publish the committed terraform/ config (plus the smoke-test overlay) as the
# terraform-config ConfigMap. Only .tf files and the lock file are included; no
# credentials, state or variable files ever go in. Refuses uncommitted changes.
set -eu
cd "$(dirname "$0")/.."
if ! git diff --quiet HEAD -- terraform/ terraform-runner/smoke_override.tf; then
  echo "terraform/ or smoke_override.tf has uncommitted changes; commit first" >&2
  exit 1
fi
kubectl create configmap terraform-config -n caldera-automation \
  --from-file=main.tf=terraform/main.tf \
  --from-file=variables.tf=terraform/variables.tf \
  --from-file=outputs.tf=terraform/outputs.tf \
  --from-file=.terraform.lock.hcl=terraform/.terraform.lock.hcl \
  --from-file=smoke_override.tf=terraform-runner/smoke_override.tf \
  --dry-run=client -o yaml | kubectl apply -f -
