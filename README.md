# CampusLink 校园网认证

CampusLink 在 OpenWrt 上为同济大学宿舍网 `TJ-DORM-WIFI` 提供 Dr.COM Portal 认证。启用后会检查联网状态，并在中继恢复时重新检测。

安装包见 [GitHub Releases](https://github.com/YaleCheng404/campuslink/releases)。选包、配置和升级方法见[安装说明](docs/INSTALL.md)。

## 构建与发布

在 Ubuntu x86_64 安装构建工具，再用 OpenWrt 官方 SDK 打包。

```sh
sudo apt-get install build-essential curl file gawk gettext git libncurses-dev libssl-dev python3 rsync unzip wget zstd
bash scripts/build-openwrt.sh 24.10.8 /tmp/openwrt-sdk-cache dist
bash scripts/build-openwrt.sh 25.12.6 /tmp/openwrt-sdk-cache dist
(cd dist && sha256sum ./*.ipk ./*.apk > SHA256SUMS)
```

本地检查运行 `bash scripts/check.sh`，需要 BusyBox、ShellCheck、Python 3 和 Node.js。与 `PKG_VERSION` 一致的 `v<版本>` 标签会触发发布流程。GitHub Actions 通过虚拟机测试后发布安装包和校验文件。

源代码采用 [GPL-3.0-only](LICENSE)。Dr.COM 协议来源见 [NOTICE.md](NOTICE.md)。
