# CampusLink 安装与配置

从 [GitHub Releases](https://github.com/YaleCheng404/campuslink/releases) 下载安装包和 `SHA256SUMS`。根据路由器的软件包管理器选包，使用 `sha256sum` 或 PowerShell 的 `Get-FileHash -Algorithm SHA256` 核对校验值。

| 包管理器 | 安装包 | 已验证的 OpenWrt 版本 |
| --- | --- | --- |
| opkg | `luci-app-campuslink_<版本>_all.ipk` | 21.02.7、24.10.8 |
| apk | `luci-app-campuslink-<版本>.apk` | 25.12.6 |

若仍在使用[旧脚本](https://github.com/YaleCheng404/campuslink/tree/a352e78)，先在旧版项目目录运行 `sh uninstall.sh`，再在 LuCI 重新填写配置。检测到旧任务时，插件会暂停认证以避免重复请求。

## 安装

在 LuCI 的 **系统 → 软件包** 上传安装包，或把安装包复制到路由器的 `/tmp` 后按包管理器执行相应命令。将文件名替换为实际下载的版本。

```sh
opkg update
opkg install /tmp/luci-app-campuslink_1.0.0-r2_all.ipk
```

```sh
apk update
apk add --allow-untrusted /tmp/luci-app-campuslink-1.0.0-r2.apk
```

`--allow-untrusted` 用于安装校验过的外部 APK。若校园网尚未连通，先给路由器接一个可联网的出口，再从固件配套的软件源安装依赖。GL.iNet 固件可从厂商管理页进入 LuCI 高级设置。

## 配置

1. 将路由器的无线中继接入 `TJ-DORM-WIFI`，确认已获得校园网地址。
2. 打开 **服务 → CampusLink 校园网认证**，填写账号、密码，选择上联接口（通常是 `wwan`），勾选 **启用服务** 并点击 **保存并应用**。
3. 在页面查看状态和日志。**立即检测** 会在离线时尝试认证，**强制认证** 会直接提交认证。高级设置可修改 Portal 地址、探测地址及检测间隔。

默认 Portal 使用 HTTP GET，认证参数在链路上为明文。账号和密码保存在权限为 `0600` 的 `/etc/config/campuslink`，备份可能包含该文件。

同格式的新包可按上述方式升级。卸载使用 `opkg remove luci-app-campuslink` 或 `apk del luci-app-campuslink`。如需一并删除凭据，检查并删除保留的配置及包管理器生成的副本。
