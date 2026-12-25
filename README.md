# 编译指南

本仓库用于按设备配置自动拉取 OpenWrt / ImmortalWrt / LiBwrt 源码、应用自定义补丁与软件包配置，并输出固件到 `firmware/` 目录。

## 1. 环境准备

推荐使用 Ubuntu LTS 或其他主流 Linux 发行版。OpenWrt 编译对磁盘空间、内存和文件系统大小写敏感性有要求，建议预留充足磁盘空间并在原生 Linux 文件系统中编译。

## 2. 安装编译依赖

```bash
sudo apt -y update
sudo apt -y full-upgrade
sudo apt install -y dos2unix libfuse-dev
sudo bash -c 'bash <(curl -sL https://build-scripts.immortalwrt.org/init_build_environment.sh)'
```

容器构建还需要已安装并可正常运行的 Docker。

## 3. 获取源码

```bash
git clone https://github.com/ZqinKing/wrt_release.git
cd wrt_release
```

## 4. 编译用法

### 交互式选择

直接运行脚本会列出当前 `wrt_core/compilecfg/*.ini` 与 `wrt_core/deconfig/*.config` 同时存在的设备配置，并提示选择构建模式：

```bash
./build.sh
```

### 直接指定设备

```bash
./build.sh <设备配置名> [debug|container|container_debug|config_preview]
```

构建模式说明：

| 模式 | 命令示例 | 说明 |
| --- | --- | --- |
| 默认 | `./build.sh x64_immwrt` | 拉取源码、应用配置、下载依赖并完整编译固件。 |
| `debug` | `./build.sh x64_immwrt debug` | 执行到 `make defconfig` 后停止，用于检查配置，不产出固件。 |
| `container` | `./build.sh x64_immwrt container` | 使用 Docker 容器执行完整构建，减少本机环境差异。 |
| `container_debug` | `./build.sh x64_immwrt container_debug` | 在 Docker 容器中执行 debug 流程并进入交互 shell。 |
| `config_preview` | `./build.sh x64_immwrt config_preview` | 只预览配置片段组合，不拉取源码、不写构建目录。 |

可通过环境变量临时追加或移除配置片段：

```bash
ADD_CONFIG_FRAGMENTS=docker_deps ./build.sh gemtek_w1701k_immwrt config_preview
REMOVE_CONFIG_FRAGMENTS=proxy ./build.sh x64_immwrt config_preview
```

GitHub Actions 的手动构建也提供 `add_fragments` 与 `remove_fragments` 输入项，语义与上述环境变量一致。

编译完成后，脚本会从 `<BUILD_DIR>/bin/targets/` 收集固件文件到仓库根目录的 `firmware/`。每次完整构建前会清理旧的目标固件文件，`firmware/Packages.manifest` 会被移除。

## 5. 支持设备

设备配置名来自 `wrt_core/compilecfg/` 和 `wrt_core/deconfig/` 中同名文件。当前支持：

| 厂商 / 平台 | 设备 | 配置名 |
| --- | --- | --- |
| 京东云 | 雅典娜(02)、亚瑟(01)、太乙(07)、AX5(JDC版) | `jdcloud_ipq60xx_immwrt` |
| 京东云 | IPQ60xx 无 Wi-Fi 版 | `jdcloud_ipq60xx_immwrt_nowifi` |
| 京东云 | 雅典娜(02)、亚瑟(01)、太乙(07)、AX5(JDC版) - LiBwrt | `jdcloud_ipq60xx_libwrt` |
| 京东云 | 百里 / AX6000 | `jdcloud_ax6000_immwrt` |
| 阿里云 | AP8220 | `aliyun_ap8220_immwrt` |
| 阿里云 | AP8220 - LiBwrt | `aliyun_ap8220_libwrt` |
| Linksys | MX4200v1、MX4200v2、MX4300、HomeWRK（PPE+NSS） | `linksys_mx4x00_immwrt` |
| Linksys | MX4200v1、MX4200v2、MX4300、HomeWRK - LiBwrt | `linksys_mx4x00_libwrt` |
| Link | NN6000v2 | `link_nn6000v2_immwrt` |
| 奇虎 | 360v6 | `qihoo_360v6_immwrt` |
| 红米 | AX5 | `redmi_ax5_immwrt` |
| 红米 | AX6 | `redmi_ax6_immwrt` |
| 红米 | AX6 - LiBwrt | `redmi_ax6_libwrt` |
| CMCC（中国移动） | RAX3000M | `cmcc_rax3000m_immwrt` |
| Cudy | TR3000 | `cudy_tr3000_immwrt` |
| 斐讯 | N1 | `n1_immwrt` |
| 兆能 | M2 | `zn_m2_immwrt` |
| 兆能 | M2 - LiBwrt | `zn_m2_libwrt` |
| Gemtek | W1701K | `gemtek_w1701k_immwrt` |
| SuperGateway | S20L / S20P | `supergateway_s20_immwrt` |
| SuperGateway | S20M | `supergateway_s20m_immwrt` |
| Nokia | XG-040G-MD UBI | `nokia_040g_immwrt` |
| Philips / SY | LY1800、Y6010 - LiBwrt | `philips_ly1800_libwrt` |
| ZTE | ZXHN F7015TV3（电信版）- ZWRT | `zte_zx27913x_zwrt` |
| x86 | X64 | `x64_immwrt` |

示例：

```bash
./build.sh jdcloud_ipq60xx_immwrt
./build.sh aliyun_ap8220_libwrt
./build.sh redmi_ax6_libwrt container
```

### x64 的测速、下载与磁盘共享

`x64_immwrt` 内置 HomeBox、qBittorrent Static、HD-Idle 和 GoWebDAV 的 LuCI 管理页面。HomeBox 和 GoWebDAV 初次安装时默认关闭。

- 在「服务 → HomeBox」启用内网测速，浏览器访问 `http://路由器局域网地址:3300/`。
- 在「NAS → GoWebDAV」选择已挂载磁盘上的共享子目录，修改默认用户名和密码后再启用。默认端口为 `6086`，默认不允许从 WAN 访问。其他设备可用 WebDAV 客户端连接 `http://路由器局域网地址:6086/`。
- x64 和京东云 RE-CS-07 均内置 Transmission 和中文界面。京东云 IPQ60xx 的 ImmortalWrt、ImmortalWrt 无 Wi-Fi 版和 LiBwrt 均按机型选入该插件。
- 使用 Transmission 或 qBittorrent 时，建议将下载目录设在已挂载的数据盘上。HD-Idle 可按磁盘设置休眠时间，持续下载或做种时磁盘可能无法进入空闲状态。

### 固件内的 Docker 默认配置

内置 Docker 的固件沿用 Docker Hub 索引 `https://index.docker.io/v1/`，默认 Registry 镜像为 `https://docker.1ms.run/`。可在 LuCI 的 Docker 配置页修改镜像。保留配置升级时，已有的 `/etc/config/dockerd` 可能仍使用原设置。

## 6. 配置来源

每个设备由两类文件共同定义：

- `wrt_core/compilecfg/<设备配置名>.ini`：定义源码仓库、分支、构建目录、默认配置片段、可选提交哈希和容器 SDK 镜像。
- `wrt_core/deconfig/<设备配置名>.config`：定义 OpenWrt 目标平台、设备和软件包配置。

不同设备会使用不同上游源码，例如 `VIKINGYFY/immortalwrt`、`immortalwrt/immortalwrt`、`LiBwrt/openwrt-6.x`、`padavanonly/immortalwrt-mt798x` 或本仓库维护的特定分支。`BUILD_TARGET_SDK` 未配置时，容器构建默认使用 `immortalwrt/sdk:openwrt-25.12`。

构建时会按顺序组合配置：

1. `wrt_core/deconfig/common/compile_base.config`（始终生效，不可作为 fragment 名传入或移除）
2. 设备专用 `.config`（可按需用 `=n` 覆盖 `compile_base.config` 中的单项配置）
3. `wrt_core/deconfig/common/<name>.config` 中的有效配置片段

默认片段由 `compilecfg/*.ini` 的 `CONFIG_FRAGMENTS` 指定：

- 所有设备默认包含 `proxy`。
- 高通无线版按源码使用 `nss`（LiBwrt）或 `nssppe`（VIKINGYFY `owrt`，有线 PPE、无线 NSS）。京东云 nowifi 同样使用 VIKINGYFY 的 `owrt` 分支，保留有线 PPE、QoS 和 LuCI 状态显示。SS-01、CS-02、CS-07 和 Redmi AX5 京东云版均禁用无线，沿用各自的 nowifi 应用清单。
- `usb` 和 `emmc` 提供各设备共用的驱动和存储工具。Samba 和额外的文件系统按机型选择。例如京东云 IPQ60xx 普通版只在 CS-07 镜像中预装 Samba。
- 只有已显式选择 Dockerman 或明确适合运行 Docker 的设备默认包含 `docker_deps`，用于预置手动安装 Docker 所需的运行依赖，避免 NAND 空间紧张或无 USB 设备被默认加入 Docker 依赖。

`ADD_CONFIG_FRAGMENTS` 会在默认片段后追加，`REMOVE_CONFIG_FRAGMENTS` 会从最终片段中移除对应配置片段。移除只表示“不追加这个 fragment”，不会反向修改设备 `.config` 或 `compile_base.config` 中已经写明的配置。

## 7. 三方插件

三方插件主要通过 feeds 机制加入，其中 small-package 源自：

```text
https://github.com/kenzok8/small-package.git
```

HomeProxy、sing-box 和 WolUltra 取自 VIKINGYFY/packages，TCPing、xray-core 和 xray-plugin 取自 Passwall 软件包仓库。OAF 的内核模块、服务和 LuCI 应用统一取自 `destan19/OpenAppFilter`，默认关闭过滤和记录，升级时保留已有设置。AdGuardHome 的 LuCI 包保留其 Git 版本信息。CUPS 的依赖修正在最终 feeds 索引更新前完成。

默认主题为 Argon，无线初始化沿用各设备源码。Cudy TR3000 和 S20M 使用 Padavan 的 IPK 与原生软件源，其余配置使用 APK。`build.sh` 根据 `make defconfig` 的结果调用 `install_apk_distfeeds`，为 APK 固件写入 VSEAN 镜像、Fantastic Packages 25.12 软件源及公钥。CI 使用同一结果标注产物与发布说明。

相关增删和同步逻辑位于 `wrt_core/update.sh` 编排的 `wrt_core/modules/` 静态阶段。配置片段只选择 Kconfig，不负责 clone 仓库、修改 feeds 或安装 feeds。

## 8. 项目结构说明

- `build.sh`：主编译入口，负责设备选择、模式选择、配置组合、容器构建和固件收集。
- `firmware/`：完整构建后的固件输出目录，由脚本自动创建和刷新。
- `wrt_core/build_container.sh`：容器内构建入口。
- `wrt_core/update.sh`：源码更新、feeds 调整、软件包同步和补丁应用主流程。
- `wrt_core/ci/`：GitHub Actions 环境初始化与预克隆入口。
- `wrt_core/compilecfg/`：设备构建元信息 `.ini`。
- `wrt_core/deconfig/`：设备配置；`common/` 统一保存共享基础配置（`compile_base.config`）及可组合配置片段（`usb`、`emmc`、`nss`、`nssppe`、`docker_deps`、`proxy`）。
- `wrt_core/modules/`：按源码同步、目标平台、feed 包、LuCI、服务和 Netfilter 分类的函数模块；`lib/` 提供共享辅助函数。`update.sh` 保持显式阶段顺序，配置钩子分别在 `make defconfig` 前后执行。
- `wrt_core/patches/`：应用到上游源码的补丁文件。
- `wrt_core/files/`：运行时文件，包括 `uci-defaults/`、`nftables.d/`、`sbin/`、`pbr/` 和 `misc/`。
- `wrt_core/assets/`：保留离线可用性的 Lucky 二进制归档。

`x64_immwrt` 使用 `imm-x64/`，`zn_m2_libwrt` 使用 `libwrt/`。已有旧构建目录不会自动迁移或删除；启用新目录后会重新准备源码。

## 9. OAF（应用过滤）功能使用说明

当前固件默认禁用 OAF（应用过滤）功能，目的是规避 OAF 驱动可能对网络栈产生的影响。需要使用 OAF 的用户，请确认能够接受启用后的潜在影响。

新版本更新后，首次启用 OAF 需要进入命令行模式（SSH 或串口）执行：

```sh
cd /etc/init.d/
./appfilter start
uci set fwx.record.enable=1
uci commit fwx
./appfilter start
```

命令执行完成后，OAF 即完成首次初始化并启动。

## 10. iOS 局域网回环（SideStore / StikJIT）

这项功能默认关闭。启用后，fw4 会把从 `br-lan` 发往 `10.7.0.1` 的 IPv4 包送回各自的发送设备，保留端口。多台手机可同时使用，无需固定 DHCP 地址。该规则对这个 LAN 上的所有设备生效。如果现有 VPN 或内网需要访问真实的 `10.7.0.1`，请保持关闭。

在路由器上启用并检查规则。关闭时将第一行的 `1` 改成 `0`，重新执行前三行。

```sh
uci set firewall.ios_loopback.enabled='1'
fw4 check && uci commit firewall && fw4 reload
uci get firewall.ios_loopback.enabled
nft list chain inet fw4 ios_loopback
```

手机需要通过这台 OpenWrt 网关访问 `10.7.0.1`，且防火墙允许 LAN 内转发。连接 Wi-Fi，允许应用访问本地网络，关闭手机上的 LocalDevVPN 或 StosVPN。支持手动端点的 SideStore 可在 **Settings → Connection Config** 中关闭 **Use Local VPN**，把 **Device IP** 设为 `10.7.0.1`，保存后重新打开应用。配对文件和开发者模式仍按应用要求配置。

回环只负责数据包转发。强制检查本机 VPN 接口的应用版本仍可能要求开启 VPN。可参阅 [SideStore 关于路由器回环的讨论](https://github.com/SideStore/SideStore/issues/1386)、[StikJIT 集成说明](https://github.com/StikDebug/StikJIT/blob/main/INTEGRATION.md) 和 [nftables 回环原理](https://github.com/xddxdd/sidestore-vpn)。

刷新应用时可查看上面的 `counter packets` 是否增加。也可在使用同一网关的局域网电脑上运行 `python3 tests/ios_loopback_client.py`，验证双向 TCP 和 UDP 回环。规则文件 `/etc/nftables.d/ios-loopback.rules` 由 UCI 控制，保留 `.rules` 后缀可避免 fw4 自动加载。
