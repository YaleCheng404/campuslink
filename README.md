# CampusLink 校园网认证

CampusLink 在 OpenWrt 上为同济大学宿舍网 `TJ-DORM-WIFI` 提供 Dr.COM Portal 认证。启用后会检查联网状态，并在中继恢复时重新检测。

从 [GitHub Releases](https://github.com/YaleCheng404/campuslink/releases) 下载与路由器包管理器匹配的安装包。opkg 使用 IPK，apk 使用 APK。按[安装说明](docs/INSTALL.md)安装后，在 LuCI 的 **服务 → CampusLink 校园网认证** 填写配置。

## 构建与发布

在 x86_64 Linux 安装 `build-essential file gawk gettext libncurses-dev libssl-dev python3 rsync unzip zstd wget curl`，然后使用 OpenWrt 官方 SDK 构建：

```sh
bash scripts/build-openwrt.sh 24.10.8 /tmp/openwrt-sdk-cache dist
bash scripts/build-openwrt.sh 25.12.6 /tmp/openwrt-sdk-cache dist
(cd dist && sha256sum ./*.ipk ./*.apk > SHA256SUMS)
```

`bash scripts/check.sh` 使用 BusyBox、ShellCheck、Python 3 和 Node.js 运行检查。GitHub Actions 另会在 OpenWrt 虚拟机验证安装、LuCI、配置保存、升级和卸载。推送与 `PKG_VERSION` 一致的 `v<版本>` 标签会在验证通过后发布两个安装包和校验文件。

源代码采用 [GPL-3.0-only](LICENSE)。Dr.COM 协议来源见 [NOTICE.md](NOTICE.md)。
