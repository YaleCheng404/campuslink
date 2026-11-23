#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

if [[ $# != 3 ]]; then
    echo "Usage: bash $0 <24.10.8|25.12.6> <SDK download cache> <output directory>" >&2
    exit 2
fi

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=scripts/openwrt-targets.sh
source "$repo/scripts/openwrt-targets.sh"
openwrt_target "$1"
: "${sdk:?No SDK configured for this version}"
mkdir -p "$2" "$3"
cache=$(cd -- "$2" && pwd)
out=$(cd -- "$3" && pwd)

work=$(mktemp -d -t campuslink-sdk.XXXXXX)
trap 'rm -rf -- "$work"' EXIT

download_checked "$sdk" "$sdk_sha" "$cache"
tar --zstd -xf "$cache/$sdk" -C "$work" --strip-components=1
cd -- "$work"

./scripts/feeds update packages luci
./scripts/feeds install luci-base
cp -R "$repo/luci-app-campuslink" package/
cp "$repo/LICENSE" package/luci-app-campuslink/
printf '%s\n' 'CONFIG_PACKAGE_luci-app-campuslink=m' > .config
make defconfig

name=luci-app-campuslink
# The router installs the runtime dependencies from its own feeds.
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
    sed -i "s/^PKG_RELEASE:=.*$/PKG_RELEASE:=$upgrade/" "package/$name/Makefile"
    make -C "package/$name" TOPDIR="$work" V=s clean
    make -C "package/$name" TOPDIR="$work" V=s compile
    mkdir -p "$out/upgrade"
    install -m 0644 "$packages/${artifact/-r$release/-r$upgrade}" "$out/upgrade/"
fi
