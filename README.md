[English](README.md) | [简体中文](README-zh.md) | [繁體中文](README-zh-Hant.md) | [Русский](README-ru.md) | [Video en Español](https://www.youtube.com/watch?v=99qtaJU2E2k)

# OpenVPN Server Auto Setup Script

[![Build Status](https://github.com/hwdsl2/openvpn-install/actions/workflows/main.yml/badge.svg)](https://github.com/hwdsl2/openvpn-install/actions/workflows/main.yml) [![GitHub Stars](https://raw.githubusercontent.com/hwdsl2/badges/main/img/github-stars-openvpn-install.svg)](https://github.com/hwdsl2/openvpn-install/stargazers) [![License: MIT](docs/images/license.svg)](https://opensource.org/licenses/MIT)

OpenVPN server installer for Ubuntu, Debian, AlmaLinux, Rocky Linux, CentOS, Fedora, openSUSE, Amazon Linux 2 and Raspberry Pi OS.

This script will let you set up your own VPN server in just a few minutes, even if you haven't used OpenVPN before. [OpenVPN](https://openvpn.net/community-resources/reference-manual-for-openvpn-2-6/) is an open-source, robust and highly flexible VPN protocol.

**Features:**

- Fully automated OpenVPN server setup, no user input needed
- Supports interactive install using custom options
- Generates VPN profiles to auto-configure Windows, macOS, iOS and Android devices
- Supports managing OpenVPN users and certificates
- Optimizes `sysctl` settings for improved VPN performance
- Dual-stack IPv4 and IPv6 support for VPN clients

**Also available:**

- Docker VPN: [WireGuard](https://github.com/hwdsl2/docker-wireguard), [OpenVPN](https://github.com/hwdsl2/docker-openvpn), [IPsec VPN](https://github.com/hwdsl2/docker-ipsec-vpn-server), [Headscale](https://github.com/hwdsl2/docker-headscale)
- Docker AI: [Self-hosted AI Stack](https://github.com/hwdsl2/docker-ai-stack)
- :book: Book: [Privacy Tools in the Age of AI](docs/vpn-book.md), [Build Your Own VPN Server](docs/vpn-book.md)

## Installation

First, download the script on your Linux server\*:

```bash
wget -O openvpn.sh https://get.vpnsetup.net/ovpn
```

\* A cloud server, virtual private server (VPS) or dedicated server.

**Option 1:** Auto install OpenVPN using default options.

```bash
sudo bash openvpn.sh --auto
```

<details>
<summary>
See the script in action (terminal recording).
</summary>

**Note:** This recording is for demo purposes only.

<p align="center"><img src="docs/images/demo1.svg"></p>
</details>

> [!TIP]
> Optionally install [WireGuard](https://github.com/hwdsl2/wireguard-install), [IPsec VPN](https://github.com/hwdsl2/setup-ipsec-vpn) and/or [Headscale](https://github.com/hwdsl2/headscale-install) on the same server.

For servers with an external firewall (e.g. [EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-security-groups.html)/[GCE](https://cloud.google.com/firewall/docs/firewalls)), open TCP port 443 for the VPN.

**Option 2:** Interactive install using custom options.

```bash
sudo bash openvpn.sh
```

You can customize the following options: VPN server's DNS name, protocol (TCP/UDP) and port, DNS server for VPN clients and name of the first client.

For servers with an external firewall, open your selected TCP or UDP port for the VPN.

<details>
<summary>
Click here if you are unable to download.
</summary>

You may also use `curl` to download:

```bash
curl -fL -o openvpn.sh https://get.vpnsetup.net/ovpn
```

Then follow the instructions above to install.

Alternative setup URLs:

```bash
https://github.com/hwdsl2/openvpn-install/raw/master/openvpn-install.sh
https://gitlab.com/hwdsl2/openvpn-install/-/raw/master/openvpn-install.sh
```

If you are unable to download, open [openvpn-install.sh](openvpn-install.sh), then click the `Raw` button on the right. Press `Ctrl/Cmd+A` to select all, `Ctrl/Cmd+C` to copy, then paste into your favorite editor.
</details>
<details>
<summary>
Advanced: Auto install using custom options.
</summary>

Advanced users can auto install OpenVPN using custom options, by specifying command-line options when running the script. For more details, see the next section "view usage information for the OpenVPN script".

Alternatively, you may provide a Bash "here document" as input to the setup script. This method can also be used to provide input to manage users after install.

First, install OpenVPN interactively using custom options, and write down all your inputs to the script.

```bash
sudo bash openvpn.sh
```

If you need to remove OpenVPN, run the script again and select the appropriate option.

Next, create the custom install command using your inputs. Example:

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

**Note:** The install options may change in future versions of the script.
</details>
<details>
<summary>
View usage information for the OpenVPN script.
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

## High-RTT & Cross-Pacific Tuning (e.g., Mainland China ↔ US East)

This installer includes built-in performance and stability optimizations designed for long-distance, high-latency (200–300 ms RTT), and loss-prone links:

- **Modern Crypto & 1-RTT Handshake:** Fresh installs use ECDSA (`prime256v1`) certificates, `dh none` (ECDHE), `tls-version-min 1.2` (enabling TLS 1.3), and dynamic AEAD negotiation (`AES-128-GCM`, `CHACHA20-POLY1305`, `AES-256-GCM`).
- **Self-Contained High-RTT Kernel Tuning:** Configures RAM-tiered socket buffers (16 MiB on <1 GiB VPS, 32 MiB otherwise), `tcp_slow_start_after_idle = 0`, `tcp_notsent_lowat = 262144`, `tcp_mtu_probing = 1`, CGNAT-friendly TCP keepalive timers, and enables BBR with immediate egress `fq` (`flow_limit 2000`) qdisc activation.
- **Kernel TCP MSS Clamping:** Clamps forwarded TCP SYN MSS (`1260` IPv4 / `1220` IPv6) so encapsulated packets fit cleanly in a single frame across PPPoE (`1492`) and 4G/5G (`1420`) links.
- **Fast Dead-Peer Recovery & Resilience:** Uses `keepalive 10 45`, tuned `connect-retry 2 15` / `connect-timeout 15`, `tcp-queue-limit 256` / `txqueuelen 1000` (TCP) or `fast-io` + `mssfix 1320` + `replay-window 256 30` + `txqueuelen 1000` + 1 MiB UDP socket buffers (`sndbuf`/`rcvbuf 1048576`) + client-side UDP `mssfix 1320` / `explicit-exit-notify 1` (UDP), and a systemd resilience drop-in (`Restart=on-failure`, `LimitNOFILE=65536`).

> [!TIP]
> **OpenWrt / Router Clients:** Pair UDP 1194 and TCP 443 via `<connection>` failover — prefer UDP 1194 primary for lowest interactive latency (~3× lower jitter) and high multi-flow throughput once hardened, or TCP 443 primary if single-stream bulk downloads under >10% raw ISP loss matter most. For router clients performing LAN NAT across dual-subnet failover (`10.8.0.0/24` ↔ `10.9.0.0/24`), remove `persist-tun` on the router profile so `tun0` rebuilds cleanly on failover, add `txqueuelen 1000` and `fast-io`, set `net.netfilter.nf_conntrack_udp_timeout = 30` and `net.core.{r,w}mem_default = 2097152`, enable `network.globals.packet_steering = 1` on multi-core routers, and use a WAN-change hotplug + `rx_bytes` fast-path large-packet (`-s 1200`) watchdog to prevent ISP UDP blackholes without false restarts under load.

### Optional Dual-Protocol / Multi-Port Failover

Run a primary TCP 443 listener alongside a secondary UDP 1194 (or backup TCP 8443) listener sharing the same PKI and CRL, generating a unified `.ovpn` profile with `<connection>` failover blocks compatible with OpenVPN Connect 3.x (`Adaptive` / `TCP` / `UDP` mode) and OpenVPN 2.4+:

```bash
# Fresh install with TCP 443 primary + UDP 1194 failover
sudo bash openvpn.sh --auto --fallback-proto udp

# Fresh install with TCP 443 primary + TCP 8443 failover
sudo bash openvpn.sh --auto --fallback-proto tcp --fallback-port 8443
```

Open both the primary and fallback ports in your cloud firewall / security group.

### In-Place Upgrade & Diagnostics (Existing Servers)

```bash
# Audit kernel tuning, BBR/FQ, TCPMSS, ports, certificates, and OpenVPN settings
sudo bash openvpn.sh --diagnose

# Apply optimizations in-place with automatic backup and rollback on failure
sudo bash openvpn.sh --optimize

# Upgrade an existing single-instance server and add a UDP 1194 failover listener
sudo bash openvpn.sh --optimize --fallback-proto udp
sudo bash openvpn.sh --exportclient client
```

## Community

- 📬 [Subscribe for project updates](https://selfhostedstack.beehiiv.com/subscribe?utm_campaign=vpn) (1–2 emails/month) — get free VPN and AI deployment guides (PDF)
- 💬 Join the [r/selfhostedstack](https://www.reddit.com/r/selfhostedstack/) community for discussions
- ⭐ Star the repository if you find it useful — it helps others discover it

## Next steps

After setup, you can run the script again to manage users or uninstall OpenVPN.

Get your computer or device to use the VPN. Please refer to:

**[Configure OpenVPN Clients](docs/clients.md)**

**Read [:book: VPN book](docs/vpn-book.md) to access [extra content](https://ko-fi.com/post/Support-this-project-and-get-access-to-supporter-o-O5O7FVF8J).**

Enjoy your very own VPN! :sparkles::tada::rocket::sparkles:

## Credits

This script is based on the great work of [Nyr and contributors](https://github.com/Nyr/openvpn-install), with enhancements and changes for compatibility with the [Setup IPsec VPN](https://github.com/hwdsl2/setup-ipsec-vpn) project.

<details>
<summary>
List of enhancements over Nyr/openvpn-install.
</summary>

- Improved compatibility with Setup IPsec VPN
- Improved script reliability, user input and output
- Supports auto install using default or custom options
- Supports using a DNS name as server address
- Added support for openSUSE Linux
- Added support for Amazon Linux 2
- Supports exporting configuration for an existing VPN client
- Supports listing existing VPN clients
- Supports custom DNS server(s) for VPN clients
- Supports command-line options for managing VPN clients
- Optimizes `sysctl` settings for improved VPN performance
- Improved creation of client config files when using `sudo`

...and more!
</details>

## License

MIT
