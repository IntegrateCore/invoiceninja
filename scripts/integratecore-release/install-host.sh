#!/usr/bin/env bash
# Run as the host administrator from a trusted checkout. Only public keys are installed.
set -euo pipefail
[[ $(id -u) == 0 ]] || { echo 'Run as the host administrator' >&2; exit 1; }
umask 077
source_dir=$(cd -- "$(dirname -- "$0")" && pwd)
target=${1:?staging or production}
keyfile=${2:?release public key file}
case "$target" in staging|production) ;; *) exit 2 ;; esac
install_dir=/usr/local/libexec/invoiceninja-release
key_for() {
    local file=$1 type blob comment
    ssh-keygen -l -f "$file" >/dev/null
    read -r type blob comment < "$file"
    [[ $type == ssh-ed25519 && $blob =~ ^[a-zA-Z0-9+/=]+$ ]]
    printf '%s %s' "$type" "$blob"
}
install_identity() {
    local name=$1 key=$2 command=$3 home=/var/lib/$1
    if ! id "$name" >/dev/null 2>&1; then
        useradd --system --no-create-home --home-dir "$home" --shell /bin/sh "$name"
    fi
    [[ $(getent passwd "$name" | cut -d: -f6) == "$home" ]]
    install -d -m 755 -o root -g root "$home" "$home/.ssh"
    local file
    file=$(mktemp "$home/.ssh/authorized_keys.XXXXXXXX")
    printf 'restrict,command="%s" %s\n' "$command" "$key" > "$file"
    chmod 644 "$file"
    mv -fT "$file" "$home/.ssh/authorized_keys"
}
release_key=$(key_for "$keyfile")
install -d -m 755 "$install_dir"
for script in common.sh host.sh receive.sh; do
    install -m 755 "$source_dir/$script" "$install_dir/$script.next"
    mv -fT "$install_dir/$script.next" "$install_dir/$script"
done
sudoers=$(mktemp)
trap 'rm -f -- "$sudoers"' EXIT
printf 'invoice-release ALL=(root) NOPASSWD: %s/receive.sh %s\n' "$install_dir" "$target" > "$sudoers"
visudo -cf "$sudoers" >/dev/null
install -m 440 "$sudoers" /etc/sudoers.d/invoice-release
install_identity invoice-release "$release_key" "/usr/bin/sudo -n $install_dir/receive.sh $target"
if [[ $# == 4 && $target == production ]]; then
    relay_key=$(key_for "$3")
    address=$(python3 -c 'import ipaddress,sys; a=ipaddress.IPv4Address(sys.argv[1]); assert a in ipaddress.IPv4Network("100.64.0.0/10"); print(a)' "$4")
    [[ -x /usr/bin/nc ]]
    install_identity invoice-relay "$relay_key" "/usr/bin/nc $address 22"
fi
