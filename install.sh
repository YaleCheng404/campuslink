#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only

set -eu
[ "$#" -eq 0 ] || { printf '用法：%s\n' "$0" >&2; exit 2; }
repo_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/deploy-lib.sh
. "$repo_dir/scripts/deploy-lib.sh"

require_openwrt_root
[ -x "$CRON" ] || die '找不到 OpenWrt cron 服务。'
if [ ! -d "${AUTH%/*}" ] || [ ! -d "${CONF%/*}" ]; then
    die '缺少 OpenWrt 程序或配置目录。'
fi

for file in campus-auth.sh campus-auth.conf.example 95-campus-auth; do
    [ -r "$repo_dir/$file" ] || die "安装文件不可读：$file"
    sh -n "$repo_dir/$file" || die "安装文件语法有误：$file"
done
sh "$repo_dir/campus-auth.sh" --check-deps || die '请安装上述依赖后重试。'

mkdir -p "${HOOK%/*}" "${CRONTAB%/*}"
umask 077
if [ ! -e "$CONF" ]; then
    touch "$DISABLE"
    replace_file "$repo_dir/campus-auth.conf.example" "$CONF" 600
    printf '已暂停自动认证。填写 %s 后再恢复运行。\n' "$CONF"
else
    if [ ! -f "$CONF" ] || [ -L "$CONF" ]; then
        die "配置必须是常规文件：$CONF"
    fi
    chmod 600 "$CONF"
fi
replace_file "$repo_dir/campus-auth.sh" "$AUTH" 700
replace_file "$repo_dir/95-campus-auth" "$HOOK" 755
write_crontab install
"$CRON" enable
"$CRON" restart
printf 'CampusLink 已安装，日志可用 logread -e campus-auth 查看。\n'
