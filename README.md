# CampusLink 校园网认证

CampusLink 在 OpenWrt 上为同济大学宿舍网 `TJ-DORM-WIFI` 提供 Dr.COM Portal 认证。启用后会检查联网状态，并在中继恢复时重新检测。

安装包见 [GitHub Releases](https://github.com/YaleCheng404/campuslink/releases)。选包、配置和升级方法见[安装说明](docs/INSTALL.md)。

## 从源码构建

在 Ubuntu x86_64 上用 OpenWrt 官方 SDK 构建 IPK 和 APK。

```sh
sudo apt-get install build-essential curl file gawk gettext git libncurses-dev libssl-dev python3 rsync unzip wget zstd
bash scripts/build-openwrt.sh 24.10.8 /tmp/openwrt-sdk-cache dist
bash scripts/build-openwrt.sh 25.12.6 /tmp/openwrt-sdk-cache dist
(cd dist && sha256sum ./*.ipk ./*.apk > SHA256SUMS)
```

本地检查运行 `bash scripts/check.sh`，需要 BusyBox、ShellCheck、Python 3 和 Node.js。

源代码采用 [GPL-3.0-only](LICENSE)。Dr.COM 协议来源见 [NOTICE.md](NOTICE.md)。
