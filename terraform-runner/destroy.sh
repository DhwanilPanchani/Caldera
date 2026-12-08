#!/bin/sh
# Idempotent destroy. -lock-timeout lets an in-flight apply finish first.
export HOME=/work TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=/work/.terraform
# preStop hook output is not kept by Kubernetes; mirror it to the container's stdout
# (PID 1) so it shows up in `kubectl logs`.
if [ "$$" != "1" ] && [ -w /proc/1/fd/1 ]; then exec >>/proc/1/fd/1 2>&1; fi
echo "$(date -u +%FT%TZ) destroy.sh: start"
[ -f /work/main.tf ] || exit 0
if [ ! -s /state/terraform.tfstate ]; then
  echo "destroy: no state, nothing to destroy"
  exit 0
fi
terraform -chdir=/work destroy -auto-approve -input=false -lock-timeout=120s -state=/state/terraform.tfstate
