# CampusLink：同济大学宿舍校园网自动认证

CampusLink 在 GL.iNet MT3600BE / OpenWrt 路由器中继 `TJ-DORM-WIFI` 时，用已授权的校园网账号登录 Dr.COM Portal。项目根据提供的 MT3600BE 适配方案整理，登录原理和请求参数参考 Linho / Linho1219 的原文。[《宿舍智能家居折腾日志 4：网络进阶篇》之“宿舍网络 Portal 登录原理”][source]

## 安装与首次验证

1. 在路由器管理界面将无线中继连接到 `TJ-DORM-WIFI`，并确认路由器已获得校园网 IP。原适配环境的逻辑接口是 `wwan`，无线设备是 `apclii0`。脚本通过 `ifstatus` 查询实际设备。
2. 以 root 登录路由器。确认有 `curl`、`ifstatus`、`jsonfilter`、`flock`、`logger`，以及 `iw` 或 `iwinfo`。`flock` 需要支持 `-n` 和 `-E`，可使用固件软件源中的 util-linux `flock`。根据固件选用其自带的包管理器和匹配的软件源。可运行 `sh campus-auth.sh --check-deps` 检查命令是否存在。
3. 在电脑上克隆仓库或下载 ZIP，将解压后的完整目录复制到路由器。进入该目录后执行：

   ```sh
   sh install.sh
   vi /etc/campus-auth.conf
   ```

4. 将 `USERNAME` 和 `PASSWORD` 替换为自己的校园网凭据，核对接口与 SSID。首次安装处于暂停状态。保存配置后恢复运行并查看日志：

   ```sh
   rm -f /etc/campus-auth.disabled
   /usr/bin/campus-auth.sh
   logread -e campus-auth
   ```

如果路由器已经联网，普通检测会静默退出。若要验证 Portal 请求本身，可在确定连着目标 SSID 时手动加 `--force`。

## 配置

| 字段 | 默认值或填写要求 |
| --- | --- |
| `LOGIN_URL` | `http://172.21.0.62/drcom/login`，同济宿舍网的 Dr.COM Portal 地址 |
| `USERNAME`、`PASSWORD` | 在路由器上填写的校园网账号与密码 |
| `UPLINK` | `wwan`，OpenWrt 的逻辑接口名，同时决定 Hotplug 监听的接口 |
| `EXPECTED_SSID` | `TJ-DORM-WIFI`，区分大小写 |
| `PROBE_URL` | `http://connect.rom.miui.com/generate_204`，主探测地址 |
| `PROBE_FALLBACK_URL` | `http://www.gstatic.com/generate_204`，备用探测地址。旧配置不含此项时使用默认值 |

配置是由 root 读取的 Shell 文件，权限为 `600`。变量赋值的 `=` 两边不能有空格。优先用单引号包裹值，这样空格、`$`、`&` 和反斜杠会按字面保留。值中若有单引号，例如 `abc'def`，写成 `PASSWORD='abc'\''def'`。真实配置只保存在路由器上。

**认证走 HTTP GET。** URL 编码用于正确传递特殊字符，链路上的查询参数仍是明文。文件权限只限制路由器本地对配置文件的读取。请仅在获授权的可信校园网络中使用自己的账号，排查问题时避免公开配置、认证请求地址或抓包内容。

## 运行方式

- cron 每五分钟执行一次。配置中的接口触发 `ifup` 时，Hotplug 等待八秒再启动脚本。
- 脚本检查暂停标记、接口状态及当前 SSID，再尝试获取非阻塞文件锁。两个触发器同时启动时，锁由先获得它的进程持有，另一个进程退出。
- 脚本依次探测主、备地址，任一返回 HTTP `204` 即视为已联网。否则向 Portal 发送认证请求。Portal 确认后稍作等待并复查联网状态。
- 请求使用 IPv4，并通过 `curl --interface` 绑定中继设备。`--noproxy '*'` 禁用 curl 的显式代理，透明代理与策略路由仍由固件和上游网络决定。

| 操作 | 在路由器执行 |
| --- | --- |
| 暂停 | `touch /etc/campus-auth.disabled` |
| 恢复 | `rm -f /etc/campus-auth.disabled` |
| 手动检测 | `/usr/bin/campus-auth.sh` |
| 强制认证 | `/usr/bin/campus-auth.sh --force` |
| 查看日志 | `logread -e campus-auth` |

强制模式只跳过认证前的联网探测，仍遵守接口、SSID、暂停和并发限制。暂停后，此前已发送的请求可能继续完成。脚本退出码 `0` 表示探测成功或条件不满足而跳过，`1` 表示配置、依赖或认证异常，`2` 表示命令用法有误。

## 排查

- **手动执行没有日志**：查看暂停标记，再运行 `ifstatus wwan`（如修改过 `UPLINK`，使用对应接口名）。确认 `up` 为 `true`，并用 `iw dev <设备名> link` 或 `iwinfo <设备名> info` 核对 SSID。正常联网、锁被占用或条件不符时也会静默退出。
- **Portal 未确认登录**：核对账号、密码、Portal 地址与校园网套餐。在相同中继下通过浏览器验证账号是否仍能正常登录。脚本不会打印 Portal 响应体或认证 URL。
- **Portal 已接受认证，但探测失败**：检查中继出口的 DNS 和主、备探测地址是否确实返回 `204`。必要时把两项改为从该中继可达的 HTTP 204 服务。持续探测失败会在后续触发时再次尝试认证。
- **缺少 `flock`**：从匹配固件的软件源安装提供该命令的包。即使没有进程持锁，`/tmp/campus-auth.flock` 也会保留，这是正常状态。

## 升级与卸载

将新版本完整目录复制到路由器，再运行 `sh install.sh`。安装器更新程序和任务，并保留已有配置和暂停状态。若此前手动安装过附件中的同名任务，安装器会一并接管对应的 cron 行与 Hotplug 文件。

```sh
sh uninstall.sh           # 移除脚本和任务，保留配置及暂停标记
sh uninstall.sh --purge   # 另外删除保存账号和密码的配置及暂停标记
```

卸载只处理 CampusLink 的文件与定时任务，保留无线中继和其他 cron 任务。

## 验证、来源与许可

仓库的 GitHub Actions 执行 ShellCheck、BusyBox `ash` 语法检查和离线模拟测试。模拟测试覆盖触发逻辑、认证分支、并发及安装卸载。实际校园网认证和各 GL.iNet 固件的行为仍需在对应路由器上验证。

本项目的代码与文档采用 GNU General Public License v3.0（`GPL-3.0-only`）。[完整许可证](LICENSE)

Portal 协议参考 Linho / Linho1219 的文章。原文使用 CC BY 4.0。改动和许可范围记录在[来源说明](NOTICE.md)中。

[source]: https://notes.linho.cc/%E6%9D%82%E9%A1%B9/%E6%99%BA%E8%83%BD%E5%AE%B6%E5%B1%85%E6%8A%98%E8%85%BE%E6%97%A5%E5%BF%97/4-%E7%BD%91%E7%BB%9C%E8%BF%9B%E9%98%B6%E7%AF%87#%E5%AE%BF%E8%88%8D%E7%BD%91%E7%BB%9C-portal-%E7%99%BB%E5%BD%95%E5%8E%9F%E7%90%86
