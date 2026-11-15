#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only

set -eu
case "$#:${1-}" in
    0:|1:--purge) ;;
    *) printf '用法：%s [--purge]\n' "$0" >&2; exit 2 ;;
esac
repo_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/deploy-lib.sh
. "$repo_dir/scripts/deploy-lib.sh"

require_openwrt_root
umask 077
touch "$DISABLE"
write_crontab remove
rm -f "$HOOK" "$AUTH"
if [ -x "$CRON" ] && [ -f "$CRONTAB" ]; then
    "$CRON" restart
fi

if [ "${1-}" = --purge ]; then
    rm -f "$CONF" "$DISABLE"
    printf 'CampusLink 已卸载，项目配置已删除。\n'
else
    printf 'CampusLink 已卸载。配置保留在 %s，重新安装后仍为暂停状态。\n' "$CONF"
fi
