#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

if [[ $# != 3 ]]; then
    echo "Usage: bash $0 <OpenWrt SDK version> <SDK download cache> <output directory>" >&2
    exit 2
fi

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=scripts/openwrt-targets.sh
source "$repo/scripts/openwrt-targets.sh"
openwrt_target "$1"
: "${sdk:?No SDK configured for this version}"
mkdir -p "$2" "$3"
cache=$(realpath -- "$2")
out=$(realpath -- "$3")

work=$(mktemp -d -t campuslink-sdk.XXXXXX)
trap 'rm -rf -- "$work"' EXIT

download_checked "$sdk" "$sdk_sha" "$cache"
tar --zstd -xf "$cache/$sdk" -C "$work" --strip-components=1
cd -- "$work"

./scripts/feeds update packages luci
./scripts/feeds install luci-base
name=luci-app-campuslink
cp -R "$repo/$name" package/
cp "$repo/LICENSE" "package/$name/"
printf 'CONFIG_PACKAGE_%s=m\n' "$name" > .config
make defconfig

make -C "package/$name" TOPDIR="$work" V=s compile
version=$(sed -n 's/^PKG_VERSION:=//p' "package/$name/Makefile")
release=$(sed -n 's/^PKG_RELEASE:=//p' "package/$name/Makefile")
case "$extension" in
    ipk) artifact="${name}_${version}-r${release}_all.ipk" ;;
    apk) artifact="$name-$version-r$release.apk" ;;
esac

packages=bin/packages/x86_64/base
install -m 0644 "$packages/$artifact" "$out/"
if [[ ${BUILD_UPGRADE_FIXTURE:-0} == 1 ]]; then
    upgrade=$((release + 1))
    make -C "package/$name" TOPDIR="$work" V=s clean
    make -C "package/$name" TOPDIR="$work" V=s PKG_RELEASE="$upgrade" compile
    mkdir -p "$out/upgrade"
    install -m 0644 "$packages/${artifact/-r$release/-r$upgrade}" "$out/upgrade/"
fi
