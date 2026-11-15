#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

if [[ $# != 5 ]]; then
    echo "Usage: bash $0 <OpenWrt version> <download cache> <package> <upgrade package> <log directory>" >&2
    exit 2
fi

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=scripts/openwrt-targets.sh
source "$repo/scripts/openwrt-targets.sh"
openwrt_target "$1"
mkdir -p "$2" "$5"
log=$(realpath "$5")
download_checked "$image" "$image_sha" "$2"
work=$(mktemp -d -t campuslink-vm.XXXXXX)

cleanup() {
    if [[ -n ${vm:-} ]]; then
        kill "$vm" 2>/dev/null || true
        wait "$vm" 2>/dev/null || true
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT

# Some official images have trailing bytes after the gzip stream. The complete
# archive has already been verified against its pinned SHA-256.
gzip -qdc "$2/$image" > "$work/router.img" || [[ $? == 2 && -s "$work/router.img" ]]
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
qemu-system-x86_64 -m 384 -smp 2 -display none -no-reboot -monitor none \
    -serial "file:$log/console.log" -drive "file=$work/router.img,format=raw" \
    -nic "user,model=e1000,net=192.168.1.0/24,host=192.168.1.2,dns=192.168.1.3,hostfwd=tcp:127.0.0.1:$port-192.168.1.1:22" \
    >"$log/qemu.log" 2>&1 &
vm=$!

ssh_guest() {
    ssh -F /dev/null -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
        -o "UserKnownHostsFile=$work/known_hosts" -o ConnectTimeout=3 \
        -p "$port" root@127.0.0.1 "$@"
}

for _ in {1..45}; do
    kill -0 "$vm" || { cat "$log/qemu.log"; exit 1; }
    if ssh_guest true 2>/dev/null; then
        break
    fi
    sleep 2
done
ssh_guest true
ssh_guest "cat > /tmp/campuslink.$extension" < "$3"
ssh_guest "cat > /tmp/campuslink-upgrade.$extension" < "$4"

ssh_guest "sh -s -- $extension" <<'GUEST' | tee "$log/smoke.log"
set -eu
pkg=$1

# Use the isolated VM's SLIRP gateway to download release dependencies.
ip route replace default via 192.168.1.2
uci add_list 'dhcp.@dnsmasq[0].server=192.168.1.3'
uci commit dhcp
/etc/init.d/dnsmasq restart

if [ "$pkg" = ipk ]; then
    opkg update
else
    apk update
fi

install_package() {
    if [ "$pkg" = ipk ]; then
        opkg install "$1"
    else
        apk add --allow-untrusted "$1"
    fi
}

wait_for() {
    tries=0
    while ! "$@"; do
        tries=$((tries + 1))
        [ "$tries" -lt 20 ] || return 1
        sleep 1
    done
}

rpc_value() {
    ubus call campuslink "$1" | jsonfilter -e "@.$2"
}

has_rpc() {
    ubus list campuslink | grep -qx campuslink
}

checked_link() {
    case "$(rpc_value status network)" in
        ssid_mismatch|interface_down) return 0 ;;
        *) return 1 ;;
    esac
}

installed_version() {
    if [ "$pkg" = ipk ]; then
        opkg list-installed luci-app-campuslink
    else
        apk list --installed luci-app-campuslink
    fi
}

paused() {
    [ "$(rpc_value status enabled)" = 0 ] && [ "$(rpc_value status running)" = 0 ]
}

echo 'Checking installation, disabled defaults and legacy guard'
touch /usr/bin/campus-auth.sh
install_package "/tmp/campuslink.$pkg"
wait_for has_rpc
test "$(ls -l /etc/config/campuslink | cut -c1-10)" = '-rw-------'
test "$(rpc_value status legacy)" = 1
test "$(rpc_value status running)" = 0
test "$(rpc_value check result)" = legacy
rm -f /usr/bin/campus-auth.sh
test "$(rpc_value status enabled)" = 0
test "$(rpc_value status running)" = 0
test "$(rpc_value check result)" = disabled
test -f /usr/share/luci/menu.d/luci-app-campuslink.json
test -f /usr/share/rpcd/acl.d/luci-app-campuslink.json
curl -fsS http://127.0.0.1/luci-static/resources/view/campuslink.js >/dev/null

echo 'Checking authenticated LuCI view and UCI apply'
# The temporary VM has no external management listener. Set a fixture password
# to exercise LuCI's authenticated dispatcher, not only the static JS asset.
printf '%s\n' campuslink-smoke-fixture campuslink-smoke-fixture | passwd root
curl -fsSL -c /tmp/campuslink-smoke-cookie -b /tmp/campuslink-smoke-cookie \
    --data-urlencode luci_username=root --data-urlencode luci_password=campuslink-smoke-fixture \
    http://127.0.0.1/cgi-bin/luci/admin/services/campuslink >/tmp/campuslink-smoke-page
if ! grep -Fq "ui.instantiateView('campuslink')" /tmp/campuslink-smoke-page; then
    echo 'LuCI did not render the CampusLink view'
    grep -E '<title>|instantiateView|name="luci_password"' /tmp/campuslink-smoke-page || :
    exit 1
fi
echo 'Authenticated LuCI dispatcher rendered the CampusLink view'

sid=$(ubus call session login '{"username":"root","password":"campuslink-smoke-fixture"}' |
    jsonfilter -e '@.ubus_rpc_session')
test -n "$sid"
ubus call uci set "$(cat <<EOF
{"ubus_rpc_session":"$sid","config":"campuslink","section":"main","values":{"enabled":"1","uplink":"loopback","username":"fixture-user","password":"fixture'pass &+\$ 中文"}}
EOF
)"
ubus call uci apply "{\"ubus_rpc_session\":\"$sid\",\"rollback\":false}"
if ! wait_for checked_link; then
    ubus call campuslink status
    logread -e campuslink
    exit 1
fi
echo 'UCI apply started procd and checked the configured link'
test "$(rpc_value status running)" = 1
saved=$(uci get campuslink.main.password)
test "$saved" = "fixture'pass &+\$ 中文"
test "$(ls -l /etc/config/campuslink | cut -c1-10)" = '-rw-------'

logger -t campuslink 'CampusLink smoke marker'
logger -t other-app 'unrelated smoke marker'
sleep 1
logs=$(rpc_value logs text)
if ! printf '%s\n' "$logs" | grep -q 'CampusLink smoke marker'; then
    echo 'Log RPC did not return the plugin marker'
    logread -e 'CampusLink smoke marker'
    exit 1
fi
if printf '%s\n' "$logs" | grep -q 'unrelated smoke marker'; then
    echo 'Unrelated log was returned' >&2
    exit 1
fi

echo 'Checking upgrade and removal'
before=$(installed_version)
test -n "$before"
install_package "/tmp/campuslink-upgrade.$pkg"
wait_for has_rpc
after=$(installed_version)
test -n "$after"
if [ "$before" = "$after" ]; then
    printf 'Expected package version to change, found: %s\n' "$after"
    exit 1
fi
test "$(uci get campuslink.main.password)" = "$saved" || { echo 'Saved password changed'; exit 1; }
test "$(ls -l /etc/config/campuslink | cut -c1-10)" = '-rw-------' ||
    { echo 'The configuration file mode changed'; exit 1; }
test "$(uci get campuslink.main.enabled)" = 1 || { echo 'Enabled setting changed'; exit 1; }
echo 'Upgrade preserved settings and configuration permissions'
uci set campuslink.main.enabled=0
uci commit campuslink
/etc/init.d/campuslink reload
if ! wait_for paused; then
    ubus call campuslink status
    exit 1
fi

if [ "$pkg" = ipk ]; then
    opkg remove luci-app-campuslink
else
    apk del luci-app-campuslink
fi
test ! -e /usr/sbin/campuslink
test ! -e /etc/hotplug.d/iface/95-campuslink
test ! -e /etc/rc.d/S95campuslink
echo 'CampusLink package lifecycle smoke test passed'
GUEST
