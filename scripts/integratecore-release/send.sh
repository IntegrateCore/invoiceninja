#!/usr/bin/env bash
set -euo pipefail
umask 077
source "$(dirname "$0")/common.sh"
read_handoff "$1"
[[ $backend == "$GITHUB_SHA" ]] || fail "Deployment SHA mismatch"
[[ $SSH_HOST =~ ^[a-zA-Z0-9.-]+$ && $SSH_PORT =~ ^[0-9]{1,5}$ ]] || fail "Invalid SSH endpoint"
state=$(mktemp -d)
trap 'rm -rf -- "$state"' EXIT
printf '%s\n' "$SSH_KEY" > "$state/target"
printf '%s\n' "$SSH_KNOWN_HOSTS" > "$state/known_hosts"
cat > "$state/config" <<EOF
Host *
    BatchMode yes
    IdentitiesOnly yes
    StrictHostKeyChecking yes
    UserKnownHostsFile $state/known_hosts
    GlobalKnownHostsFile /dev/null
    ConnectTimeout 12
    ServerAliveInterval 20
    ServerAliveCountMax 6
    LogLevel ERROR
Host invoice-target
    User invoice-release
    IdentityFile $state/target
    HostKeyAlias invoice-target
EOF
case "$GITHUB_REF_NAME" in
    dev)
        printf '%s\n' "$RELAY_KEY" > "$state/relay"
        cat >> "$state/config" <<EOF
    ProxyCommand ssh -F $state/config -T invoice-relay
Host invoice-relay
    HostName $SSH_HOST
    Port $SSH_PORT
    User invoice-relay
    IdentityFile $state/relay
    HostKeyAlias invoice-relay
EOF
        ;;
    main) printf '    HostName %s\n    Port %s\n' "$SSH_HOST" "$SSH_PORT" >> "$state/config" ;;
    *) fail "Unknown deployment branch" ;;
esac
# Only this job's temporary packages:read credential reaches the receiver over pinned SSH.
printf '%s\n' apply "$handoff" "$GITHUB_ACTOR" "$REGISTRY_TOKEN" | ssh -F "$state/config" -T invoice-target
