#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only

CONF=/etc/campus-auth.conf
DISABLE=/etc/campus-auth.disabled
LOCK=/tmp/campus-auth.flock

log() {
    logger -t campus-auth "$1"
}

check_dependencies() {
    missing=0
    for cmd in curl ifstatus jsonfilter flock logger; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            printf '缺少命令：%s\n' "$cmd" >&2
            missing=1
        fi
    done
    if ! command -v iw >/dev/null 2>&1 && ! command -v iwinfo >/dev/null 2>&1; then
        printf '至少需要 iw 或 iwinfo 中的一种\n' >&2
        missing=1
    fi
    return "$missing"
}

case "$#:${1-}" in
    1:--check-deps) check_dependencies; exit $? ;;
    0:|1:--force) ;;
    *) printf '用法：%s [--force]\n' "$0" >&2; exit 2 ;;
esac

[ ! -e "$DISABLE" ] || exit 0

if ! check_dependencies; then
    # 依赖检查的明细已写到 stderr，避免重复日志。
    if command -v logger >/dev/null 2>&1; then
        log 'ERROR: 缺少运行依赖，请执行安装检查'
    fi
    exit 1
fi

if [ ! -r "$CONF" ]; then
    log 'ERROR: 读取配置失败'
    exit 1
fi

LOGIN_URL=
USERNAME=
PASSWORD=
UPLINK=
EXPECTED_SSID=
PROBE_URL=
PROBE_FALLBACK_URL=http://www.gstatic.com/generate_204
# shellcheck source=/dev/null
. "$CONF"

if [ -z "$LOGIN_URL" ] || [ -z "$USERNAME" ] || [ -z "$PASSWORD" ] ||
   [ -z "$UPLINK" ] || [ -z "$EXPECTED_SSID" ] || [ -z "$PROBE_URL" ] ||
   [ -z "$PROBE_FALLBACK_URL" ] || [ "$USERNAME" = '填写你的校园网账号' ] ||
   [ "$PASSWORD" = '填写你的校园网密码' ]; then
    log 'ERROR: 配置缺少必填项或仍使用占位符'
    exit 1
fi

find_uplink() {
    status=$(ifstatus "$UPLINK" 2>/dev/null) || return 1
    up=$(printf '%s\n' "$status" | jsonfilter -e '@.up') || return 1
    [ "$up" = true ] || return 1

    dev=$(printf '%s\n' "$status" | jsonfilter -e '@.l3_device')
    if [ -z "$dev" ]; then
        dev=$(printf '%s\n' "$status" | jsonfilter -e '@.device')
    fi
    if [ -z "$dev" ]; then
        log 'ERROR: 无法获取中继设备'
        return 2
    fi

    ssid=
    if command -v iw >/dev/null 2>&1; then
        ssid=$(iw dev "$dev" link 2>/dev/null | sed -n 's/^[[:space:]]*SSID: //p')
    fi
    if [ -z "$ssid" ] && command -v iwinfo >/dev/null 2>&1; then
        ssid=$(iwinfo "$dev" info 2>/dev/null | sed -n 's/.*ESSID: "\(.*\)".*/\1/p')
    fi
    [ "$ssid" = "$EXPECTED_SSID" ]
}

require_uplink() {
    find_uplink
    case $? in
        0) ;;
        1) exit 0 ;;
        *) exit 1 ;;
    esac
}

require_uplink

# 保留锁文件的 inode，避免一个进程持有旧锁时另一个进程锁住新文件。
umask 077
exec 9>>"$LOCK"
flock -n -E 75 9
case $? in
    0) ;;
    75) exit 0 ;;
    *) log 'ERROR: 无法获取认证锁'; exit 1 ;;
esac

wifi_curl() {
    # -q 禁止加载 curlrc，--globoff 让配置中的 URL 按字面值使用。
    curl -q --globoff --ipv4 --interface "$dev" --noproxy '*' \
        --proto '=http,https' --connect-timeout 4 --max-time 12 "$@" 9>&-
}

test_url() {
    code=$(wifi_curl -s -o /dev/null -w '%{http_code}' --url "$1" 2>/dev/null) || return 1
    [ "$code" = 204 ]
}

check_online() {
    test_url "$PROBE_URL" || test_url "$PROBE_FALLBACK_URL"
}

if [ "${1-}" != --force ] && check_online; then
    exit 0
fi

# 探测可能跨越重连，发送凭据前重新确认当前接口与 SSID。
require_uplink
[ ! -e "$DISABLE" ] || exit 0
log 'INFO: 开始 Portal 认证'

response=$(wifi_curl -fs --get \
    --data-urlencode 'callback=dr1003' \
    --data-urlencode "DDDDD=$USERNAME" \
    --data-urlencode "upass=$PASSWORD" \
    --data-urlencode '0MKKey=123456' \
    --data-urlencode 'R1=0' \
    --data-urlencode 'R2=' \
    --data-urlencode 'R3=0' \
    --data-urlencode 'R6=0' \
    --data-urlencode 'para=00' \
    --data-urlencode 'v6ip=' \
    --data-urlencode 'terminal_type=1' \
    --data-urlencode 'lang=zh-cn' \
    --data-urlencode 'jsVersion=4.1' \
    --data-urlencode "v=$(date +%s)$$" \
    --data-urlencode 'lang=zh' \
    --url "$LOGIN_URL" 2>/dev/null)
rc=$?
if [ "$rc" -ne 0 ]; then
    log "ERROR: Portal 请求失败，curl=$rc"
    exit 1
fi

# 去掉正文两端空白，匹配固定回调，始终当作数据解析。
response=${response#"${response%%[![:space:]]*}"}
response=${response%"${response##*[![:space:]]}"}
response=${response%;}
case "$response" in
    dr1003\(*\))
        payload=${response#dr1003(}
        payload=${payload%)}
        result=$(printf '%s\n' "$payload" | jsonfilter -e '@.result' 2>/dev/null) || result=
        ;;
    *) result= ;;
esac

case "$result" in
    1|ok) log 'INFO: Portal 已接受认证' ;;
    *) log 'WARN: Portal 未确认登录成功'; exit 1 ;;
esac

sleep 3
if find_uplink && check_online; then
    log 'SUCCESS: 校园网已连接'
    exit 0
fi
log 'WARN: Portal 已接受认证，但网络检测失败'
exit 1
