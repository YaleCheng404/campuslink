#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

cd "$(dirname -- "$0")/.."
root=luci-app-campuslink/root
shell_files=(
    "$root/usr/sbin/campuslink"
    "$root/usr/libexec/rpcd/campuslink"
    "$root/etc/init.d/campuslink"
    "$root/etc/hotplug.d/iface/95-campuslink"
)
shellcheck -s sh "${shell_files[@]}"
shellcheck -x scripts/{build-openwrt,openwrt-targets,smoke-openwrt,check}.sh
for file in "${shell_files[@]}"; do
    busybox ash -n "$file"
done

"${NODE:-node}" --check luci-app-campuslink/htdocs/luci-static/resources/view/campuslink.js
for file in "$root"/usr/share/{luci/menu.d,rpcd/acl.d}/*.json; do
    python3 -m json.tool "$file" >/dev/null
done
TEST_SHELL="${TEST_SHELL:-busybox ash}" python3 -B -m unittest discover -s tests -v
