#!/bin/sh
# On start: terraform init && apply. Then idle until SIGTERM, then destroy.
# State lives on a PVC (/state) so a crashed container cannot orphan a billed pod.
set -u
WORK=/work
STATE=/state/terraform.tfstate
export HOME=$WORK TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=$WORK/.terraform

log() { echo "$(date -u +%FT%TZ) entrypoint: $*"; }

# ConfigMap mounts are read-only symlinks; terraform needs a writable copy.
for f in /config/*.tf /config/.terraform.lock.hcl; do
  [ -e "$f" ] && cp -L "$f" "$WORK/"
done

on_term() {
  log "SIGTERM received; destroying"
  /usr/local/bin/destroy.sh
  exit 0
}
trap on_term TERM INT

if terraform -chdir="$WORK" init -input=false \
   && terraform -chdir="$WORK" apply -auto-approve -input=false -state="$STATE"; then
  log "apply complete"
else
  log "init/apply FAILED; cleaning up any partial resources and idling (no retry loop)"
  /usr/local/bin/destroy.sh
fi

# Idle in a signal-responsive way.
while :; do sleep 1 & wait $!; done
