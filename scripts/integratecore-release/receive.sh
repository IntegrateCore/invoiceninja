#!/usr/bin/env bash
# Installed by the host administrator. The SSH key can only call this receiver for its own environment.
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"
source ./common.sh
target=${1:?Missing target}
case "$target" in staging|production) ;; *) fail "Unknown target" ;; esac
# read -n bounds the allocation. Each request field is a single newline-terminated record.
IFS= read -r -t 15 -n 16 operation
if [[ $operation == probe ]]; then
    printf 'Ready: %s\n' "$target"
    exit 0
fi
[[ $operation == apply ]] || fail "Unknown operation"
state=$(mktemp -d)
trap 'rm -rf -- "$state"' EXIT
IFS= read -r -t 15 -n 2048 payload
printf '%s\n' "$payload" > "$state/handoff.json"
read_handoff "$state/handoff.json"
require_branch_head "$target" "$backend"
IFS= read -r -t 15 -n 128 registry_user
IFS= read -r -t 15 -n 8192 registry_token
[[ -n $registry_user && $registry_user != -* && $registry_user != *[[:space:]]* ]] || fail "Invalid registry account"
[[ $registry_token =~ ^[a-zA-Z0-9_.-]+$ ]] || fail "Invalid registry authorization"
export DOCKER_CONFIG="$state/docker"
mkdir -m 700 "$DOCKER_CONFIG"
printf '%s\n' "$registry_token" | docker login ghcr.io -u "$registry_user" --password-stdin >/dev/null 2>&1
unset registry_token
logdir=/var/log/invoiceninja-release
install -d -m 700 "$logdir"
log=$(mktemp "$logdir/$target-${backend:0:12}.XXXXXXXX")
if ! bash ./host.sh "$target" apply-branch "$state/handoff.json" >"$log" 2>&1; then
    echo "Deployment failed. Private host log: ${log##*/}" >&2
    exit 1
fi
printf '%s deployment verified at %s\n' "$target" "$backend"
