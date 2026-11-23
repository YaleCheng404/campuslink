#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# shellcheck disable=SC2034
# Official x86/64 archives and SHA256 values pinned for build and smoke tests.
openwrt_target() {
    base="https://downloads.openwrt.org/releases/$1/targets/x86/64"
    image="openwrt-$1-x86-64-generic-ext4-combined.img.gz"
    case "$1" in
        24.10.8)
            sdk=openwrt-sdk-24.10.8-x86-64_gcc-13.3.0_musl.Linux-x86_64.tar.zst
            sdk_sha=ac4a0405d2eea821b06f93c14ba13ffa90ad0457648903df7dde02570027ab21
            image_sha=23872c64fdb66d0765e0d17f71453a66e7a91e9ecb10606d5f738e6d166e14ae
            extension=ipk ;;
        25.12.6)
            sdk=openwrt-sdk-25.12.6-x86-64_gcc-14.3.0_musl.Linux-x86_64.tar.zst
            sdk_sha=1864152619092e781fa36a401960c8e9ae42d6a364c44ee5f0b197ca5f3c0fcc
            image_sha=f8538784d0288b4133a99ac2a68443e4922ffde6343e80df56a5882364b9d499
            extension=apk ;;
        21.02.7)
            image_sha=39f8e1f629cfe1db985809639c2cd1de88db119544144740d968d0b6784a9d6f
            extension=ipk ;;
        *) echo "Unsupported OpenWrt version: $1" >&2; return 1 ;;
    esac
}

download_checked() (
    file=$1 digest=$2 target=$3/$1
    archive=$target
    if [[ ! -f $target ]]; then
        archive=$(mktemp "$target.XXXXXX") || exit 1
        trap 'rm -f -- "$archive"' EXIT
        curl -fsSL --retry 3 --output "$archive" "$base/$file" || exit 1
    fi
    printf '%s  %s\n' "$digest" "$archive" | sha256sum --check || exit 1
    if [[ $archive != "$target" ]]; then
        mv -f -- "$archive" "$target"
    fi
)
