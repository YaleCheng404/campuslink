#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only

AUTH=/usr/bin/campus-auth.sh
HOOK=/etc/hotplug.d/iface/95-campus-auth
CONF=/etc/campus-auth.conf
DISABLE=/etc/campus-auth.disabled
CRONTAB=/etc/crontabs/root
CRON=/etc/init.d/cron

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

require_openwrt_root() {
    if [ "$(id -u)" != 0 ] || [ ! -f /etc/openwrt_release ]; then
        die '请在 OpenWrt 上以 root 运行。'
    fi
}

replace_file() (
    src=$1 dest=$2 mode=$3
    tmp=$(mktemp "${dest}.campuslink.XXXXXX") || exit 1
    trap 'rm -f "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    cat "$src" >"$tmp" && chmod "$mode" "$tmp" && mv -f "$tmp" "$dest"
)

write_crontab() (
    action=$1
    if [ ! -f "$CRONTAB" ] && [ "$action" = remove ]; then
        exit 0
    fi

    src=/dev/null
    [ ! -f "$CRONTAB" ] || src=$CRONTAB
    tmp=$(mktemp "${CRONTAB}.campuslink.XXXXXX") || exit 1
    trap 'rm -f "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM

    # 清理本项目的 cron 行及附件里的旧版任务，保留用户的其他规则。
    awk -v cmd="$AUTH" '
        $1 == "*/5" && $2 == "*" && $3 == "*" && $4 == "*" && $5 == "*" &&
        $6 == cmd && $7 == ">/dev/null" && $8 == "2>&1" &&
        (NF == 8 || (NF == 10 && $9 == "#" && $10 == "campuslink")) { next }
        { print }
    ' "$src" >"$tmp" || exit 1
    if [ "$action" = install ]; then
        printf '*/5 * * * * %s >/dev/null 2>&1 # campuslink\n' "$AUTH" >>"$tmp" || exit 1
    fi
    chmod 600 "$tmp" && mv -f "$tmp" "$CRONTAB"
)
