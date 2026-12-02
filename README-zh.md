[English](README.md) | [简体中文](README-zh.md) | [繁體中文](README-zh-Hant.md) | [Русский](README-ru.md) | [Video en Español](https://www.youtube.com/watch?v=99qtaJU2E2k)

# OpenVPN 服务器一键安装脚本

[![Build Status](https://github.com/hwdsl2/openvpn-install/actions/workflows/main.yml/badge.svg)](https://github.com/hwdsl2/openvpn-install/actions/workflows/main.yml) [![GitHub Stars](https://raw.githubusercontent.com/hwdsl2/badges/main/img/github-stars-openvpn-install.svg)](https://github.com/hwdsl2/openvpn-install/stargazers) [![License: MIT](docs/images/license.svg)](https://opensource.org/licenses/MIT)

使用 Linux 脚本一键快速搭建自己的 OpenVPN 服务器。支持 Ubuntu, Debian, AlmaLinux, Rocky Linux, CentOS, Fedora, openSUSE, Amazon Linux 2 和 Raspberry Pi OS。

该脚本可让你在几分钟内建立自己的 VPN 服务器，即使你以前没有使用过 OpenVPN。[OpenVPN](https://openvpn.net/community-resources/reference-manual-for-openvpn-2-6/) 是一种开源、强大且高度灵活的 VPN 协议。

**功能特性：**

- 全自动的 OpenVPN 服务器配置，无需用户输入
- 支持使用自定义选项进行交互式安装
- 生成 VPN 配置文件以自动配置 Windows, macOS, iOS 和 Android 设备
- 支持管理 OpenVPN 用户和证书
- 优化 `sysctl` 设置以提高 VPN 性能
- 为 VPN 客户端提供双栈 IPv4 和 IPv6 支持

**另提供：**

- Docker VPN：[WireGuard](https://github.com/hwdsl2/docker-wireguard/blob/main/README-zh.md)、[OpenVPN](https://github.com/hwdsl2/docker-openvpn/blob/main/README-zh.md)、[IPsec VPN](https://github.com/hwdsl2/docker-ipsec-vpn-server/blob/master/README-zh.md)、[Headscale](https://github.com/hwdsl2/docker-headscale/blob/main/README-zh.md)
- Docker AI：[自托管 AI 套件](https://github.com/hwdsl2/docker-ai-stack/blob/main/README-zh.md)
- :book: Book：[Privacy Tools in the Age of AI](docs/vpn-book-zh.md)、[搭建自己的 VPN 服务器](docs/vpn-book-zh.md)

## 安装说明

首先在你的 Linux 服务器\* 上下载脚本：

```bash
wget -O openvpn.sh https://get.vpnsetup.net/ovpn
```

\* 一个云服务器，虚拟专用服务器 (VPS) 或者专用服务器。

**选项 1:** 使用默认选项自动安装 OpenVPN。

```bash
sudo bash openvpn.sh --auto
```

<details>
<summary>
查看脚本的示例输出（终端记录）。
</summary>

**注：** 此终端记录仅用于演示目的。

<p align="center"><img src="docs/images/demo1.svg"></p>
</details>

> [!TIP]
> 你可以选择在同一台服务器上安装 [WireGuard](https://github.com/hwdsl2/wireguard-install/blob/master/README-zh.md)、[IPsec VPN](https://github.com/hwdsl2/setup-ipsec-vpn/blob/master/README-zh.md) 和/或 [Headscale](https://github.com/hwdsl2/headscale-install/blob/main/README-zh.md)。

对于有外部防火墙的服务器（比如 [EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-security-groups.html)/[GCE](https://cloud.google.com/firewall/docs/firewalls)），请为 VPN 打开 TCP 端口 443。

**选项 2:** 使用自定义选项进行交互式安装。

```bash
sudo bash openvpn.sh
```

你可以自定义以下选项：VPN 服务器的域名，协议 (TCP/UDP) 和端口，VPN 客户端的 DNS 服务器以及第一个客户端的名称。

对于有外部防火墙的服务器，请为 VPN 打开所选的 TCP 或 UDP 端口。

<details>
<summary>
如果无法下载，请点这里。
</summary>

你也可以使用 `curl` 下载：

```bash
curl -fL -o openvpn.sh https://get.vpnsetup.net/ovpn
```

然后按照上面的说明安装。

或者，你也可以使用这些链接：

```bash
https://github.com/hwdsl2/openvpn-install/raw/master/openvpn-install.sh
https://gitlab.com/hwdsl2/openvpn-install/-/raw/master/openvpn-install.sh
```

如果无法下载，打开 [openvpn-install.sh](openvpn-install.sh)，然后点击右边的 `Raw` 按钮。按快捷键 `Ctrl/Cmd+A` 全选，`Ctrl/Cmd+C` 复制，然后粘贴到你喜欢的编辑器。
</details>
<details>
<summary>
高级：使用自定义选项自动安装。
</summary>

高级用户可以使用自定义选项自动安装 OpenVPN，方法是在运行脚本时指定命令行参数。有关更多信息，请参见下一节，查看 OpenVPN 脚本的使用信息。

或者，你也可以提供一个 Bash "here document" 作为安装脚本的输入。此方法还可用于在安装后提供输入以管理用户。

首先，使用自定义选项以交互方式安装 OpenVPN，并写下你对脚本的所有输入值。

```bash
sudo bash openvpn.sh
```

如需删除 OpenVPN，请再次运行脚本并选择适当的选项。

然后使用你的输入值创建自定义安装命令。例如：

```bash
sudo bash openvpn.sh <<ANSWERS
n
1
443
n
2
client
y
ANSWERS
```

**注：** 安装选项可能会在脚本的未来版本中发生变化。
</details>
<details>
<summary>
查看 OpenVPN 脚本的使用信息。
</summary>

```
Usage: bash openvpn.sh [options]

Options:

  --addclient [client name]      add a new client
  --exportclient [client name]   export configuration for an existing client
  --listclients                  list the names of existing clients
  --revokeclient [client name]   revoke an existing client
  --optimize                     apply high-RTT performance and stability optimizations in-place
  --diagnose                     run read-only health and cross-Pacific tuning diagnostics
  --uninstall                    remove OpenVPN and delete all configuration
  -y, --yes                      assume "yes" as answer to prompts when revoking a client or removing OpenVPN
  -h, --help                     show this help message and exit

Install options (optional):

  --auto                         auto install OpenVPN using default or custom options
  --listenaddr [IPv4 address]    IPv4 address that OpenVPN should listen on for requests
  --serveraddr [DNS name or IP]  server address, must be a fully qualified domain name (FQDN) or an IPv4 address
  --proto [TCP or UDP]           protocol for OpenVPN (TCP or UDP, default: TCP)
  --port [number]                port for OpenVPN (1-65535, default: 443 for TCP, 1194 for UDP)
  --fallback-proto [TCP or UDP]  optional secondary failover listener protocol (also valid with --optimize)
  --fallback-port [number]       optional secondary failover listener port (1-65535, requires --fallback-proto)
  --clientname [client name]     name for the first OpenVPN client (default: client)
  --dns1 [DNS server IP]         primary DNS server for clients (default: Google Public DNS)
  --dns2 [DNS server IP]         secondary DNS server for clients

To customize options, you may also run this script without arguments.
```
</details>

## 跨境高延迟线路调优（中国大陆上海/杭州 ↔ 美国东部）

本脚本内置面向高 RTT（210–280 ms）、晚高峰丢包抖动及国内宽带 PPPoE/5G 低 MTU 场景的性能与稳定性最佳实践：

- **现代加密栈与快速握手**：新装默认采用 ECDSA（`prime256v1`）证书、`dh none`（ECDHE）、`tls-version-min 1.2`（自动协商 TLS 1.3 缩短跨洋握手 RTT），并动态启用 `AES-128-GCM` / `CHACHA20-POLY1305` / `AES-256-GCM` 协商。
- **自包含高 RTT 内核调优**：移除外部 `sysctl` 下载依赖，按内存自动分级设置缓冲上限（<1 GiB 为 16 MiB，其余 32 MiB），启用 `tcp_slow_start_after_idle = 0`、`tcp_notsent_lowat = 262144`、`tcp_mtu_probing = 1`、CGNAT 友好型保活参数，并自动开启 BBR 与出口网卡即时 `fq`（`flow_limit 2000`）调度。
- **内核级 TCP MSS 钳制**：在 `mangle/FORWARD` 对 VPN 子网双向钳制 TCP SYN MSS（IPv4 `1260` / IPv6 `1220`），确保封装包单段通过上海/杭州 PPPoE（1492）和 4G/5G（1420）链路，避免网页转圈或 SSH 卡死。
- **快速断流自愈与服务加固**：默认 `keepalive 10 45`、客户端 `connect-retry 2 15` / `connect-timeout 15`、TCP `tcp-queue-limit 256` / `txqueuelen 1000`、UDP `fast-io` / `mssfix 1320` / `replay-window 256 30` / `txqueuelen 1000` / 服务端 1 MiB UDP 缓冲（`sndbuf`/`rcvbuf 1048576`）与客户端 UDP `mssfix 1320` / `explicit-exit-notify 1`，并配置 `systemd` 异常自动重启与防火墙启动依赖。

> [!TIP]
> **OpenWrt 路由器客户端最佳实践**：推荐用 `<connection>` 组合 UDP 1194 与 TCP 443 自动容灾——做好路由端加固后优先用 UDP 1194 主用可获得更低交互延迟（无队头阻塞）与高并发吞吐，若更看重 10%+ 高丢包晚高峰下的单流下载则保留 TCP 443 主用。路由器作为 LAN 出口做 NAT 时，在双子网容灾切换（`10.8.0.0/24` ↔ `10.9.0.0/24`）下建议移除路由器侧 `.ovpn` 中的 `persist-tun` 以避免旧 NAT 连接落入黑洞，在 `.ovpn` 中添加 `txqueuelen 1000` 与 `fast-io`，将 `nf_conntrack_udp_timeout` 设为 `30`、`net.core.{r,w}mem_default` 设为 `2097152`（2 MiB），在多核路由器开启原生 `network.globals.packet_steering = 1`，并配合仅在 IP/网关变化时触发的 `wan` hotplug 与带 `rx_bytes` 活跃流量快速放行的 1200 字节大包看门狗，既防运营商 UDP 假死又避免高负载误重启。

### 可选双协议 / 多端口自动容灾

在默认 `TCP 443` 之外按需开启第二实例（如 `UDP 1194` 或备用 `TCP 8443`），共享同一套 PKI 与 CRL，并生成包含 `<connection>` 自动故障切换块的 `.ovpn` 配置（兼容 OpenVPN Connect 3.x 的 `Adaptive` / `TCP` / `UDP` 切换模式及 OpenVPN 2.4+）：

```bash
# 全新安装：TCP 443 主通道 + UDP 1194 备用容灾
sudo bash openvpn.sh --auto --fallback-proto udp

# 全新安装：TCP 443 主通道 + TCP 8443 备用容灾
sudo bash openvpn.sh --auto --fallback-proto tcp --fallback-port 8443
```

启用双实例时，请在云服务器安全组/防火墙同时放行主端口与备用端口。

### 已有服务器原地调优与健康体检

```bash
# 只读体检：核验 BBR/FQ、高 RTT sysctl、TCPMSS 钳制、端口监听与证书有效期
sudo bash openvpn.sh --diagnose

# 原地应用调优（保留既有 PKI/DNS，自动备份并在重启异常时回滚）
sudo bash openvpn.sh --optimize

# 为已有单实例服务器原地升级并追加 UDP 1194 备用通道，随后重新导出客户端配置
sudo bash openvpn.sh --optimize --fallback-proto udp
sudo bash openvpn.sh --exportclient client
```

## 社区

- 📬 [订阅项目更新](https://selfhostedstack.beehiiv.com/subscribe?utm_campaign=vpn-zh)（每月 1–2 封邮件）——获取免费的 VPN 和 AI 部署指南（PDF，英文）
- 💬 加入 [r/selfhostedstack](https://www.reddit.com/r/selfhostedstack/) 社区参与讨论
- ⭐ 如果你觉得本项目有用，请为仓库加星——这有助于让更多人发现它。

## 下一步

安装完成后，你可以再次运行脚本来管理用户或者卸载 OpenVPN。

配置你的计算机或其它设备使用 VPN。请参见：

**[配置 OpenVPN 客户端](docs/clients-zh.md)**

**阅读 [:book: VPN book](docs/vpn-book-zh.md) 以访问[额外内容](https://ko-fi.com/post/Support-this-project-and-get-access-to-supporter-o-X8X5FVFZC)。**

开始使用自己的专属 VPN! :sparkles::tada::rocket::sparkles:

## 致谢

此脚本基于 [Nyr 和 contributors](https://github.com/Nyr/openvpn-install) 的出色工作，并进行了增强和更改以与 [Setup IPsec VPN](https://github.com/hwdsl2/setup-ipsec-vpn/blob/master/README-zh.md) 项目兼容。

<details>
<summary>
对 Nyr/openvpn-install 的改进列表。
</summary>

- 改进了与 Setup IPsec VPN 的兼容性
- 改进了脚本的可靠性，用户输入和输出
- 支持使用默认或自定义选项自动安装
- 支持使用域名作为服务器地址
- 增加了对 openSUSE Linux 的支持
- 增加了对 Amazon Linux 2 的支持
- 支持导出现有 VPN 客户端的配置
- 支持列出现有的 VPN 客户端
- 支持为 VPN 客户端自定义 DNS 服务器
- 支持使用命令行参数管理 VPN 客户端
- 优化 `sysctl` 设置以提高 VPN 性能
- 使用 `sudo` 时改进了客户端配置文件的创建

...和更多！
</details>

## 授权协议

MIT
