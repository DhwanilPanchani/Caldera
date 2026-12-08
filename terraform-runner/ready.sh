#!/bin/sh
# Ready only when Terraform state contains the pod resource.
export HOME=/work TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=/work/.terraform
[ -s /state/terraform.tfstate ] || exit 1
terraform -chdir=/work state list -state=/state/terraform.tfstate 2>/dev/null | grep -qx 'runpod_pod.this'
