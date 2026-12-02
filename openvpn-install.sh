#!/bin/bash
#
# https://github.com/hwdsl2/openvpn-install
#
# Based on the work of Nyr and contributors at:
# https://github.com/Nyr/openvpn-install
#
# Copyright (c) 2022-2026 Lin Song <linsongui@gmail.com>
# Copyright (c) 2013-2023 Nyr
#
# Released under the MIT License, see the accompanying file LICENSE.txt
# or https://opensource.org/licenses/MIT

exiterr()  { echo "Error: $1" >&2; exit 1; }
exiterr2() { exiterr "'apt-get install' failed."; }
exiterr3() { exiterr "'yum install' failed."; }
exiterr4() { exiterr "'zypper install' failed."; }

check_ip() {
	IP_REGEX='^(([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])\.){3}([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])$'
	printf '%s' "$1" | tr -d '\n' | grep -Eq "$IP_REGEX"
}

check_pvt_ip() {
	IPP_REGEX='^(10|127|172\.(1[6-9]|2[0-9]|3[0-1])|192\.168|169\.254)\.'
	printf '%s' "$1" | tr -d '\n' | grep -Eq "$IPP_REGEX"
}

check_dns_name() {
	FQDN_REGEX='^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$'
	printf '%s' "$1" | tr -d '\n' | grep -Eq "$FQDN_REGEX"
}

check_root() {
	if [ "$(id -u)" != 0 ]; then
		exiterr "This installer must be run as root. Try 'sudo bash $0'"
	fi
}

check_shell() {
	# Detect Debian users running the script with "sh" instead of bash
	if readlink /proc/$$/exe | grep -q "dash"; then
		exiterr 'This installer needs to be run with "bash", not "sh".'
	fi
}

check_kernel() {
	# Detect OpenVZ 6
	if [[ $(uname -r | cut -d "." -f 1) -eq 2 ]]; then
		exiterr "The system is running an old kernel, which is incompatible with this installer."
	fi
}

check_os() {
	if grep -qs "ubuntu" /etc/os-release; then
		os="ubuntu"
		os_version=$(grep 'VERSION_ID' /etc/os-release | cut -d '"' -f 2 | tr -d '.')
		if [[ -z "$os_version" || ! "$os_version" =~ ^[0-9]+$ || "$os_version" -lt 2004 ]]; then
			ubuntu_codename=$(grep 'UBUNTU_CODENAME' /etc/os-release | cut -d '=' -f 2 | tr -d '"')
			case "$ubuntu_codename" in
				focal)    os_version=2004 ;;
				jammy)    os_version=2204 ;;
				noble)    os_version=2404 ;;
				resolute) os_version=2604 ;;
			esac
		fi
		group_name="nogroup"
	elif [[ -e /etc/debian_version ]]; then
		os="debian"
		os_version=$(grep -oE '[0-9]+' /etc/debian_version | head -1)
		if [[ -z "$os_version" ]]; then
			debian_codename=$(grep '^DEBIAN_CODENAME' /etc/os-release 2>/dev/null | cut -d '=' -f 2)
			case "$debian_codename" in
				buster)   os_version=10 ;;
				bullseye) os_version=11 ;;
				bookworm) os_version=12 ;;
				trixie)   os_version=13 ;;
			esac
		fi
		group_name="nogroup"
	elif grep -qs "Alibaba Cloud Linux" /etc/system-release 2>/dev/null; then
		os="centos"
		al_ver=$(grep -oE '[0-9]+' /etc/system-release | head -1)
		if [[ "$al_ver" -ge 3 ]]; then
			os_version=9
		else
			os_version=7
		fi
		group_name="nobody"
	elif [[ -e /etc/almalinux-release || -e /etc/rocky-release || -e /etc/centos-release ]]; then
		os="centos"
		os_version=$(grep -shoE '[0-9]+' /etc/almalinux-release /etc/rocky-release /etc/centos-release | head -1)
		group_name="nobody"
	elif grep -qs "Amazon Linux release 2 " /etc/system-release; then
		os="centos"
		os_version="7"
		group_name="nobody"
	elif grep -qs "Amazon Linux release 2023" /etc/system-release; then
		exiterr "Amazon Linux 2023 is not supported."
	elif [[ -e /etc/fedora-release ]]; then
		os="fedora"
		os_version=$(grep -oE '[0-9]+' /etc/fedora-release | head -1)
		group_name="nobody"
	elif [[ -e /etc/redhat-release ]]; then
		os="rhel"
		os_version=$(grep -oE '[0-9]+' /etc/redhat-release | head -1)
		group_name="nobody"
	elif [[ -e /etc/SUSE-brand && "$(head -1 /etc/SUSE-brand)" == "openSUSE" ]] \
		|| grep -qs '^ID=.*opensuse' /etc/os-release; then
		os="openSUSE"
		if [[ -e /etc/SUSE-brand ]]; then
			os_version=$(tail -1 /etc/SUSE-brand | grep -oE '[0-9\\.]+')
		else
			os_version=$(grep 'VERSION_ID' /etc/os-release | cut -d '"' -f 2)
		fi
		group_name="nogroup"
	else
		exiterr "This installer seems to be running on an unsupported distribution.
Supported distros are Ubuntu, Debian, AlmaLinux, Rocky Linux, CentOS, RHEL, Fedora, openSUSE and Amazon Linux 2."
	fi
}

check_os_ver() {
	if [[ "$os" == "ubuntu" && "$os_version" -lt 2004 ]]; then
		exiterr "Ubuntu 20.04 or higher is required to use this installer.
This version of Ubuntu is too old and unsupported."
	fi
	if [[ "$os" == "debian" && "$os_version" -lt 10 ]]; then
		exiterr "Debian 10 or higher is required to use this installer.
This version of Debian is too old and unsupported."
	fi
	if [[ "$os" == "centos" && "$os_version" -lt 8 ]]; then
		if ! grep -qs "Amazon Linux release 2 " /etc/system-release; then
			exiterr "CentOS 8 or higher is required to use this installer.
This version of CentOS is too old and unsupported."
		fi
	fi
	if [[ "$os" == "rhel" && "$os_version" -lt 8 ]]; then
		exiterr "RHEL 8 or higher is required to use this installer.
This version of RHEL is too old and unsupported."
	fi
}

check_tun() {
	if [[ ! -e /dev/net/tun ]] || ! ( exec 7<>/dev/net/tun ) 2>/dev/null; then
		exiterr "The system does not have the TUN device available.
TUN needs to be enabled before running this installer."
	fi
}

set_client_name() {
	# Allow a limited set of characters to avoid conflicts
	client=$(sed 's/[^0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-]/_/g' <<< "$unsanitized_client")
}

normalize_protocol() {
	case "$1" in
		[tT][cC][pP]|[tT][cC][pP]-*|[tT][cC][pP][46])
			echo tcp
			;;
		[uU][dD][pP]|[uU][dD][pP][46])
			echo udp
			;;
		*)
			return 1
			;;
	esac
}

get_default_protocol() {
	echo tcp
}

get_default_port() {
	case "$1" in
		tcp)
			echo 443
			;;
		udp)
			echo 1194
			;;
		*)
			exiterr "Invalid protocol. Must be TCP or UDP."
			;;
	esac
}

get_default_fallback_port() {
	local fb_proto="$1"
	local prim_proto="$2"
	local prim_port="$3"
	case "$fb_proto" in
		udp)
			if [ "$prim_proto" = "udp" ] && [ "$prim_port" = "1194" ]; then
				echo 1195
			else
				echo 1194
			fi
			;;
		tcp)
			if [ "$prim_proto" = "tcp" ] && [ "$prim_port" = "443" ]; then
				echo 8443
			else
				echo 443
			fi
			;;
		*)
			exiterr "Invalid fallback protocol. Must be TCP or UDP."
			;;
	esac
}

check_fallback_collision() {
	local prim_proto="$1"
	local prim_port="$2"
	local fb_proto="$3"
	local fb_port="$4"
	if [ "$prim_proto" = "$fb_proto" ] && [ "$prim_port" = "$fb_port" ]; then
		return 1
	fi
	return 0
}

validate_port_number() {
	[[ "$1" =~ ^[0-9]+$ && "$1" -ge 1 && "$1" -le 65535 ]]
}

get_selected_protocol() {
	[ -n "$server_proto" ] && echo "$server_proto" || get_default_protocol
}

get_selected_port() {
	[ -n "$server_port" ] && echo "$server_port" || get_default_port "$1"
}

get_selected_fallback_port() {
	local fb_proto="$1"
	local prim_proto="$2"
	local prim_port="$3"
	[ -n "$fallback_port" ] && echo "$fallback_port" || get_default_fallback_port "$fb_proto" "$prim_proto" "$prim_port"
}

get_protocol_text() {
	case "$1" in
		tcp)
			echo TCP
			;;
		udp)
			echo UDP
			;;
	esac
}

get_service_name() {
	local instance="$1"
	if [ "$os" = "openSUSE" ]; then
		echo "openvpn@${instance}.service"
	else
		echo "openvpn-server@${instance}.service"
	fi
}

is_systemd_running() {
	[ -d /run/systemd/system ] && hash systemctl 2>/dev/null
}

port_is_in_use() {
	local check_protocol="$1"
	local check_port="$2"
	local socket_list

	validate_port_number "$check_port" || return 1

	if hash ss 2>/dev/null; then
		# Avoid 'ss -H' because older iproute2 (e.g. Amazon Linux 2) does not support -H
		if [ "$check_protocol" = "tcp" ]; then
			socket_list=$(ss -ltn 2>/dev/null | tail -n +2)
		else
			socket_list=$(ss -lun 2>/dev/null | tail -n +2)
		fi
	elif hash netstat 2>/dev/null; then
		if [ "$check_protocol" = "tcp" ]; then
			socket_list=$(netstat -ltn 2>/dev/null)
		else
			socket_list=$(netstat -lnu 2>/dev/null)
		fi
	else
		return 1
	fi

	awk -v check_port="$check_port" '$4 ~ "(^|[^0-9])" check_port "$" { found=1 } END { exit found ? 0 : 1 }' <<< "$socket_list"
}

check_port_available_for() {
	local check_proto="$1"
	local check_port="$2"
	local flag_hint="$3"
	local proto_text
	proto_text=$(get_protocol_text "$check_proto")
	if port_is_in_use "$check_proto" "$check_port"; then
		if [ "$auto" = 0 ] && [ "$optimize_ovpn" = 0 ]; then
			echo "Port $proto_text/$check_port is already in use. Choose another port."
			return 1
		fi
		exiterr "Port $proto_text/$check_port is already in use. Specify a different $flag_hint."
	fi
	return 0
}

check_port_available() {
	check_port_available_for "$protocol" "$port" "--port"
}

parse_args() {
	while [ "$#" -gt 0 ]; do
		case $1 in
			--auto)
				auto=1
				shift
				;;
			--addclient)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				add_client=1
				unsanitized_client="$2"
				shift 2
				;;
			--exportclient)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				export_client=1
				unsanitized_client="$2"
				shift 2
				;;
			--listclients)
				list_clients=1
				shift
				;;
			--revokeclient)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				revoke_client=1
				unsanitized_client="$2"
				shift 2
				;;
			--uninstall)
				remove_ovpn=1
				shift
				;;
			--optimize)
				optimize_ovpn=1
				shift
				;;
			--diagnose)
				diagnose_ovpn=1
				shift
				;;
			--listenaddr)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				listen_addr="$2"
				shift 2
				;;
			--serveraddr)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				server_addr="$2"
				shift 2
				;;
			--proto)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				server_proto="$2"
				shift 2
				;;
			--port)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				server_port="$2"
				shift 2
				;;
			--fallback-proto)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				fallback_proto="$2"
				shift 2
				;;
			--fallback-port)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				fallback_port="$2"
				shift 2
				;;
			--clientname)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				first_client_name="$2"
				shift 2
				;;
			--dns1)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				dns1="$2"
				shift 2
				;;
			--dns2)
				[ "$#" -lt 2 ] && show_usage "Missing value for $1."
				dns2="$2"
				shift 2
				;;
			-y|--yes)
				assume_yes=1
				shift
				;;
			-h|--help)
				show_usage
				;;
			*)
				show_usage "Unknown parameter: $1"
				;;
		esac
	done
}

check_args() {
	local action_count
	local prim_proto_check
	local prim_port_check
	local fb_port_check

	if [ "$auto" != 0 ] && [ -e "$OVPN_CONF" ]; then
		show_usage "Invalid parameter '--auto'. OpenVPN is already set up on this server."
	fi
	action_count=$((add_client + export_client + list_clients + revoke_client + remove_ovpn + optimize_ovpn + diagnose_ovpn + auto))
	if [ "$action_count" -gt 1 ]; then
		show_usage "Invalid parameters. Specify only one action option at a time."
	fi
	if [ ! -e "$OVPN_CONF" ]; then
		st_text="You must first set up OpenVPN before"
		[ "$add_client" = 1 ] && exiterr "$st_text adding a client."
		[ "$export_client" = 1 ] && exiterr "$st_text exporting a client."
		[ "$list_clients" = 1 ] && exiterr "$st_text listing clients."
		[ "$revoke_client" = 1 ] && exiterr "$st_text revoking a client."
		[ "$optimize_ovpn" = 1 ] && exiterr "$st_text optimizing OpenVPN."
		[ "$diagnose_ovpn" = 1 ] && exiterr "$st_text diagnosing OpenVPN."
		[ "$remove_ovpn" = 1 ] && exiterr "Cannot remove OpenVPN because it has not been set up on this server."
	fi
	if [ "$((add_client + export_client + revoke_client))" = 1 ] && [ -n "$first_client_name" ]; then
		show_usage "Invalid parameters. '--clientname' can only be specified when installing OpenVPN."
	fi
	if [ -n "$listen_addr" ] || [ -n "$server_addr" ] || [ -n "$server_proto" ] \
		|| [ -n "$server_port" ] || [ -n "$first_client_name" ] || [ -n "$dns1" ]; then
		if [ -e "$OVPN_CONF" ]; then
			show_usage "Invalid parameters. OpenVPN is already set up on this server."
		elif [ "$auto" = 0 ]; then
			show_usage "Invalid parameters. You must specify '--auto' when using these parameters."
		fi
	fi
	if [ -z "$fallback_proto" ] && [ -n "$fallback_port" ]; then
		show_usage "Invalid fallback port. '--fallback-port' cannot be specified without '--fallback-proto'."
	fi
	if [ -n "$fallback_proto" ]; then
		if [ -e "$OVPN_CONF" ] && [ "$optimize_ovpn" = 0 ]; then
			show_usage "Invalid parameters. '--fallback-proto' requires '--optimize' on an existing installation."
		elif [ ! -e "$OVPN_CONF" ] && [ "$auto" = 0 ]; then
			show_usage "Invalid parameters. You must specify '--auto' when using '--fallback-proto'."
		fi
	fi
	if [ "$add_client" = 1 ]; then
		set_client_name
		if [ -z "$client" ]; then
			exiterr "Invalid client name. Use one word only, no special characters except '-' and '_'."
		elif [ -e "$OVPN_DIR/easy-rsa/pki/issued/$client.crt" ]; then
			exiterr "$client: invalid name. Client already exists."
		fi
	fi
	if [ "$export_client" = 1 ] || [ "$revoke_client" = 1 ]; then
		set_client_name
		if [ -z "$client" ] || [ ! -e "$OVPN_DIR/easy-rsa/pki/issued/$client.crt" ]; then
			exiterr "Invalid client name, or client does not exist."
		fi
	fi
	if [ -n "$listen_addr" ] && ! check_ip "$listen_addr"; then
		show_usage "Invalid listen address. Must be an IPv4 address."
	fi
	if [ -n "$listen_addr" ] && [ -z "$server_addr" ]; then
		show_usage "You must also specify the server address if the listen address is specified."
	fi
	if [ -n "$server_addr" ] && { ! check_dns_name "$server_addr" && ! check_ip "$server_addr"; }; then
		exiterr "Invalid server address. Must be a fully qualified domain name (FQDN) or an IPv4 address."
	fi
	if [ -n "$first_client_name" ]; then
		unsanitized_client="$first_client_name"
		set_client_name
		if [ -z "$client" ]; then
			exiterr "Invalid client name. Use one word only, no special characters except '-' and '_'."
		fi
	fi
	if [ -n "$server_proto" ]; then
		if ! server_proto=$(normalize_protocol "$server_proto"); then
			exiterr "Invalid protocol. Must be TCP or UDP."
		fi
	fi
	if [ -n "$server_port" ] && ! validate_port_number "$server_port"; then
		exiterr "Invalid port. Must be an integer between 1 and 65535."
	fi
	if [ -n "$fallback_proto" ]; then
		if ! fallback_proto=$(normalize_protocol "$fallback_proto"); then
			exiterr "Invalid fallback protocol. Must be TCP or UDP."
		fi
	fi
	if [ -n "$fallback_port" ] && ! validate_port_number "$fallback_port"; then
		exiterr "Invalid fallback port. Must be an integer between 1 and 65535."
	fi
	if [ "$auto" = 1 ] && [ -n "$fallback_proto" ]; then
		prim_proto_check=$(get_selected_protocol)
		prim_port_check=$(get_selected_port "$prim_proto_check")
		fb_port_check=$(get_selected_fallback_port "$fallback_proto" "$prim_proto_check" "$prim_port_check")
		if ! check_fallback_collision "$prim_proto_check" "$prim_port_check" "$fallback_proto" "$fb_port_check"; then
			exiterr "Fallback listener ($fallback_proto/$fb_port_check) cannot match primary listener ($prim_proto_check/$prim_port_check)."
		fi
	fi
	if { [ -n "$dns1" ] && ! check_ip "$dns1"; } \
		|| { [ -n "$dns2" ] && ! check_ip "$dns2"; }; then
		exiterr "Invalid DNS server(s)."
	fi
	if [ -z "$dns1" ] && [ -n "$dns2" ]; then
		show_usage "Invalid DNS server. --dns2 cannot be specified without --dns1."
	fi
	if [ -n "$dns1" ]; then
		dns=7
	else
		dns=2
	fi
}

check_nftables() {
	if [ "$os" = "centos" ] || [ "$os" = "rhel" ]; then
		if grep -qs "hwdsl2 VPN script" /etc/sysconfig/nftables.conf \
			|| systemctl is-active --quiet nftables 2>/dev/null; then
			exiterr "This system has nftables enabled, which is not supported by this installer."
		fi
	fi
}

install_wget() {
	# Detect some Debian minimal setups where neither wget nor curl are installed
	if ! hash wget 2>/dev/null && ! hash curl 2>/dev/null; then
		if [ "$auto" = 0 ]; then
			echo "Wget is required to use this installer."
			read -n1 -r -p "Press any key to install Wget and continue..."
		fi
		export DEBIAN_FRONTEND=noninteractive
		(
			set -x
			apt-get -yqq update || apt-get -yqq update
			apt-get -yqq install wget >/dev/null
		) || exiterr2
	fi
}

install_iproute() {
	if ! hash ip 2>/dev/null; then
		if [ "$auto" = 0 ]; then
			echo "iproute is required to use this installer."
			read -n1 -r -p "Press any key to install iproute and continue..."
		fi
		if [ "$os" = "debian" ] || [ "$os" = "ubuntu" ]; then
			export DEBIAN_FRONTEND=noninteractive
			(
				set -x
				apt-get -yqq update || apt-get -yqq update
				apt-get -yqq install iproute2 >/dev/null
			) || exiterr2
		elif [ "$os" = "openSUSE" ]; then
			(
				set -x
				zypper install iproute2 >/dev/null
			) || exiterr4
		else
			(
				set -x
				yum -y -q install iproute >/dev/null
			) || exiterr3
		fi
	fi
}

show_header() {
cat <<'EOF'

OpenVPN Script
https://github.com/hwdsl2/openvpn-install
EOF
}

show_header2() {
cat <<'EOF'

Welcome to this OpenVPN server installer!
GitHub: https://github.com/hwdsl2/openvpn-install

EOF
}

show_header3() {
cat <<'EOF'

Copyright (c) 2022-2026 Lin Song
Copyright (c) 2013-2023 Nyr
EOF
}

show_usage() {
	if [ -n "$1" ]; then
		echo "Error: $1" >&2
	fi
	show_header
	show_header3
cat 1>&2 <<EOF

Usage: bash $0 [options]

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
EOF
	exit 1
}

show_welcome() {
	if [ "$auto" = 0 ]; then
		show_header2
		echo 'I need to ask you a few questions before starting setup.'
		echo 'You can use the default options and just press enter if you are OK with them.'
	else
		show_header
		op_text=default
		if [ -n "$listen_addr" ] || [ -n "$server_addr" ] || [ -n "$server_proto" ] \
			|| [ -n "$server_port" ] || [ -n "$fallback_proto" ] || [ -n "$fallback_port" ] \
			|| [ -n "$first_client_name" ] || [ -n "$dns1" ]; then
			op_text=custom
		fi
		echo
		echo "Starting OpenVPN setup using $op_text options."
	fi
}

show_dns_name_note() {
cat <<EOF

Note: Make sure this DNS name '$1'
      resolves to the IPv4 address of this server.
EOF
}

enter_server_address() {
	echo
	echo "Do you want OpenVPN clients to connect to this server using a DNS name,"
	printf "e.g. vpn.example.com, instead of its IP address? [y/N] "
	read -r response
	case $response in
		[yY][eE][sS]|[yY])
			use_dns_name=1
			echo
			;;
		*)
			use_dns_name=0
			;;
	esac
	if [ "$use_dns_name" = 1 ]; then
		read -rp "Enter the DNS name of this VPN server: " server_addr_i
		until check_dns_name "$server_addr_i"; do
			echo "Invalid DNS name. You must enter a fully qualified domain name (FQDN)."
			read -rp "Enter the DNS name of this VPN server: " server_addr_i
		done
		detect_ip
		public_ip="$server_addr_i"
		show_dns_name_note "$public_ip"
	else
		detect_ip
		check_nat_ip
	fi
}

find_public_ip() {
	ip_url1="http://ipv4.icanhazip.com"
	ip_url2="http://ip1.dynupdate.no-ip.com"
	# Get public IP and sanitize with grep
	get_public_ip=$(grep -m 1 -oE '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' <<< "$(wget -T 10 -t 1 -4qO- "$ip_url1" || curl -m 10 -4Ls "$ip_url1")")
	if ! check_ip "$get_public_ip"; then
		get_public_ip=$(grep -m 1 -oE '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' <<< "$(wget -T 10 -t 1 -4qO- "$ip_url2" || curl -m 10 -4Ls "$ip_url2")")
	fi
}

detect_ip() {
	# If system has a single IPv4, it is selected automatically.
	if [[ $(ip -4 addr | grep inet | grep -vEc '127(\.[0-9]{1,3}){3}') -eq 1 ]]; then
		ip=$(ip -4 addr | grep inet | grep -vE '127(\.[0-9]{1,3}){3}' | cut -d '/' -f 1 | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}')
	else
		# Use the IP address on the default route
		ip=$(ip -4 route get 1 | sed 's/ uid .*//' | awk '{print $NF;exit}' 2>/dev/null)
		if ! check_ip "$ip"; then
			find_public_ip
			ip_match=0
			if [ -n "$get_public_ip" ]; then
				ip_list=$(ip -4 addr | grep inet | grep -vE '127(\.[0-9]{1,3}){3}' | cut -d '/' -f 1 | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}')
				while IFS= read -r line; do
					if [ "$line" = "$get_public_ip" ]; then
						ip_match=1
						ip="$line"
					fi
				done <<< "$ip_list"
			fi
			if [ "$ip_match" = 0 ]; then
				if [ "$auto" = 0 ] && [ "${optimize_ovpn:-0}" = 0 ]; then
					echo
					echo "Which IPv4 address should be used?"
					num_of_ip=$(ip -4 addr | grep inet | grep -vEc '127(\.[0-9]{1,3}){3}')
					ip -4 addr | grep inet | grep -vE '127(\.[0-9]{1,3}){3}' | cut -d '/' -f 1 | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}' | nl -s ') '
					read -rp "IPv4 address [1]: " ip_num
					until [[ -z "$ip_num" || "$ip_num" =~ ^[0-9]+$ && "$ip_num" -le "$num_of_ip" ]]; do
						echo "$ip_num: invalid selection."
						read -rp "IPv4 address [1]: " ip_num
					done
					[[ -z "$ip_num" ]] && ip_num=1
				else
					ip_num=1
				fi
				ip=$(ip -4 addr | grep inet | grep -vE '127(\.[0-9]{1,3}){3}' | cut -d '/' -f 1 | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}' | sed -n "$ip_num"p)
			fi
		fi
	fi
	if ! check_ip "$ip"; then
		echo "Error: Could not detect this server's IP address." >&2
		echo "Abort. No changes were made." >&2
		exit 1
	fi
}

check_nat_ip() {
	# If $ip is a private IP address, the server must be behind NAT
	if check_pvt_ip "$ip"; then
		find_public_ip
		if ! check_ip "$get_public_ip"; then
			if [ "$auto" = 0 ] && [ "${optimize_ovpn:-0}" = 0 ]; then
				echo
				echo "This server is behind NAT. What is the public IPv4 address?"
				read -rp "Public IPv4 address: " public_ip
				until check_ip "$public_ip"; do
					echo "Invalid input."
					read -rp "Public IPv4 address: " public_ip
				done
			else
				echo "Error: Could not detect this server's public IP." >&2
				echo "Abort. No changes were made." >&2
				exit 1
			fi
		else
			public_ip="$get_public_ip"
		fi
	fi
}

show_config() {
	if [ "$auto" != 0 ]; then
		selected_protocol=$(get_selected_protocol)
		echo
		if [ -n "$listen_addr" ]; then
			echo "Listen address: $listen_addr"
		fi
		if [ -n "$server_addr" ]; then
			echo "Server address: $server_addr"
		else
			printf '%s' "Server IP: "
			[ -n "$public_ip" ] && printf '%s\n' "$public_ip" || printf '%s\n' "$ip"
		fi
		proto_text=$(get_protocol_text "$selected_protocol")
		port_text=$(get_selected_port "$selected_protocol")
		[ -n "$first_client_name" ] && client_text="$client" || client_text=client
		if [ -n "$dns1" ] && [ -n "$dns2" ]; then
			dns_text="$dns1, $dns2"
		elif [ -n "$dns1" ]; then
			dns_text="$dns1"
		else
			dns_text="Google Public DNS"
		fi
		echo "Port: $proto_text/$port_text"
		if [ -n "$fallback_proto" ]; then
			fb_proto_text=$(get_protocol_text "$fallback_proto")
			fb_port_text=$(get_selected_fallback_port "$fallback_proto" "$selected_protocol" "$port_text")
			echo "Fallback port: $fb_proto_text/$fb_port_text"
		fi
		echo "Client name: $client_text"
		echo "Client DNS: $dns_text"
	fi
}

detect_ipv6() {
	ip6=""
	if [[ $(ip -6 addr | grep -c 'inet6 [23]') -ne 0 ]]; then
		ip6=$(ip -6 addr | grep 'inet6 [23]' | cut -d '/' -f 1 | grep -oE '([0-9a-fA-F]{0,4}:){1,7}[0-9a-fA-F]{0,4}' | sed -n 1p)
	fi
}

select_protocol() {
	if [ "$auto" = 0 ]; then
		echo
		echo "Which protocol should OpenVPN use?"
		echo "   1) TCP (recommended)"
		echo "   2) UDP (faster if UDP is reliable)"
		read -rp "Protocol [1]: " protocol
		until [[ -z "$protocol" || "$protocol" =~ ^[12]$ ]]; do
			echo "$protocol: invalid selection."
			read -rp "Protocol [1]: " protocol
		done
		case "$protocol" in
			1|"")
			protocol=tcp
			;;
			2)
			protocol=udp
			;;
		esac
	else
		protocol=$(get_selected_protocol)
	fi
}

select_port() {
	default_port=$(get_default_port "$protocol")
	if [ "$auto" = 0 ]; then
		while true; do
			echo
			echo "Which port should OpenVPN listen on?"
			read -rp "Port [$default_port]: " port
			until [[ -z "$port" ]] || validate_port_number "$port"; do
				echo "$port: invalid port."
				read -rp "Port [$default_port]: " port
			done
			[[ -z "$port" ]] && port="$default_port"
			check_port_available && break
		done
	else
		port=$(get_selected_port "$protocol")
		check_port_available
	fi
}

select_fallback() {
	local response
	local default_fb_choice
	local fb_choice
	local default_fb_port

	fallback_protocol=""
	if [ "$auto" = 0 ]; then
		echo
		echo "Do you want to configure a secondary failover listener"
		printf "(e.g. UDP 1194 or backup TCP port for automatic client failover)? [y/N] "
		read -r response
		case $response in
			[yY][eE][sS]|[yY])
				;;
			*)
				fallback_port=""
				return 0
				;;
		esac
		if [ "$protocol" = "tcp" ]; then
			default_fb_choice=2
		else
			default_fb_choice=1
		fi
		echo
		echo "Which protocol should the fallback listener use?"
		echo "   1) TCP"
		echo "   2) UDP"
		read -rp "Fallback protocol [$default_fb_choice]: " fb_choice
		until [[ -z "$fb_choice" || "$fb_choice" =~ ^[12]$ ]]; do
			echo "$fb_choice: invalid selection."
			read -rp "Fallback protocol [$default_fb_choice]: " fb_choice
		done
		[[ -z "$fb_choice" ]] && fb_choice="$default_fb_choice"
		case "$fb_choice" in
			1) fallback_protocol=tcp ;;
			2) fallback_protocol=udp ;;
		esac
		default_fb_port=$(get_default_fallback_port "$fallback_protocol" "$protocol" "$port")
		while true; do
			echo
			echo "Which port should the fallback listener use?"
			read -rp "Fallback port [$default_fb_port]: " fallback_port
			until [[ -z "$fallback_port" ]] || validate_port_number "$fallback_port"; do
				echo "$fallback_port: invalid port."
				read -rp "Fallback port [$default_fb_port]: " fallback_port
			done
			[[ -z "$fallback_port" ]] && fallback_port="$default_fb_port"
			if ! check_fallback_collision "$protocol" "$port" "$fallback_protocol" "$fallback_port"; then
				echo "Fallback port cannot match the primary listener ($protocol/$port). Choose another port."
				continue
			fi
			check_port_available_for "$fallback_protocol" "$fallback_port" "--fallback-port" && break
		done
	elif [ -n "$fallback_proto" ]; then
		fallback_protocol="$fallback_proto"
		fallback_port=$(get_selected_fallback_port "$fallback_protocol" "$protocol" "$port")
		if ! check_fallback_collision "$protocol" "$port" "$fallback_protocol" "$fallback_port"; then
			exiterr "Fallback listener ($fallback_protocol/$fallback_port) cannot match primary listener ($protocol/$port)."
		fi
		check_port_available_for "$fallback_protocol" "$fallback_port" "--fallback-port"
	fi
}

enter_custom_dns() {
	read -rp "Enter primary DNS server: " dns1
	until check_ip "$dns1"; do
		echo "Invalid DNS server."
		read -rp "Enter primary DNS server: " dns1
	done
	read -rp "Enter secondary DNS server (Enter to skip): " dns2
	until [ -z "$dns2" ] || check_ip "$dns2"; do
		echo "Invalid DNS server."
		read -rp "Enter secondary DNS server (Enter to skip): " dns2
	done
}

select_dns() {
	if [ "$auto" = 0 ]; then
		echo
		echo "Select a DNS server for the clients:"
		echo "   1) Current system resolvers"
		echo "   2) Google Public DNS"
		echo "   3) Cloudflare DNS"
		echo "   4) OpenDNS"
		echo "   5) Quad9"
		echo "   6) AdGuard DNS"
		echo "   7) Custom"
		read -rp "DNS server [2]: " dns
		until [[ -z "$dns" || "$dns" =~ ^[1-7]$ ]]; do
			echo "$dns: invalid selection."
			read -rp "DNS server [2]: " dns
		done
	else
		dns=2
	fi
	if [ "$dns" = 7 ]; then
		enter_custom_dns
	fi
}

enter_first_client_name() {
	if [ "$auto" = 0 ]; then
		echo
		echo "Enter a name for the first client:"
		read -rp "Name [client]: " unsanitized_client
		set_client_name
		[[ -z "$client" ]] && client=client
	else
		if [ -n "$first_client_name" ]; then
			unsanitized_client="$first_client_name"
			set_client_name
		else
			client=client
		fi
	fi
}

show_setup_ready() {
	if [ "$auto" = 0 ]; then
		echo
		echo "OpenVPN installation is ready to begin."
	fi
}

check_firewall() {
	# Install a firewall if firewalld or iptables are not already available
	if ! systemctl is-active --quiet firewalld.service 2>/dev/null && ! hash iptables 2>/dev/null; then
		if [[ "$os" == "centos" || "$os" == "fedora" || "$os" == "rhel" ]]; then
			firewall="firewalld"
		elif [[ "$os" == "openSUSE" ]]; then
			firewall="firewalld"
		elif [[ "$os" == "debian" || "$os" == "ubuntu" ]]; then
			firewall="iptables"
		fi
		if [[ "$firewall" == "firewalld" ]]; then
			# We don't want to silently enable firewalld, so we give a subtle warning
			# If the user continues, firewalld will be installed and enabled during setup
			echo
			echo "Note: firewalld, which is required to manage routing tables, will also be installed."
		fi
	fi
}

abort_and_exit() {
	echo "Abort. No changes were made." >&2
	exit 1
}

confirm_setup() {
	if [ "$auto" = 0 ]; then
		printf "Do you want to continue? [Y/n] "
		read -r response
		case $response in
			[yY][eE][sS]|[yY]|'')
				:
				;;
			*)
				abort_and_exit
				;;
		esac
	fi
}

show_start_setup() {
	echo
	echo "Installing OpenVPN, please wait..."
}

configure_systemd_resilience() {
	local instance="$1"
	local svc_name
	local dropin_dir
	local dropin_file
	local sd_dir="${SYSTEMD_DIR:-/etc/systemd/system}"

	svc_name=$(get_service_name "$instance")
	dropin_dir="$sd_dir/${svc_name}.d"
	dropin_file="$dropin_dir/99-openvpn-resilience.conf"
	mkdir -p "$dropin_dir"
cat > "$dropin_file" <<'EOF'
[Unit]
After=network-online.target openvpn-iptables.service
Wants=network-online.target

[Service]
Restart=on-failure
RestartSec=3s
LimitNOFILE=65536
ExecStartPre=-/bin/sh -c 'iface=$$(ip -4 route show default 2>/dev/null | awk "/default/ {for(i=1;i<=NF;i++) if(\$$i==\"dev\") {print \$$(i+1); exit}}"); [ -n "$$iface" ] && [ "$$(tc qdisc show dev "$$iface" 2>/dev/null | awk "NR==1 {print \$$2}")" = "fq" ] && tc qdisc replace dev "$$iface" root fq flow_limit 2000 || true'
EOF
	# Disable LimitNPROC inside containers to avoid systemd cgroup conflicts
	if systemd-detect-virt -cq 2>/dev/null; then
		echo "LimitNPROC=infinity" >> "$dropin_file"
	fi
	if is_systemd_running; then
		systemctl daemon-reload >/dev/null 2>&1 || true
	fi
}

setup_systemd_resilience() {
	configure_systemd_resilience "server"
	if [ -n "$fallback_protocol" ] || [ -e "$OVPN_FALLBACK_CONF" ]; then
		configure_systemd_resilience "server-fallback"
	fi
}

install_pkgs() {
	if [[ "$os" = "debian" || "$os" = "ubuntu" ]]; then
		export DEBIAN_FRONTEND=noninteractive
		(
			set -x
			apt-get -yqq update || apt-get -yqq update
			apt-get -yqq --no-install-recommends install openvpn >/dev/null
		) || exiterr2
		(
			set -x
			apt-get -yqq install openssl ca-certificates $firewall >/dev/null
		) || exiterr2
	elif [[ "$os" = "centos" ]]; then
		if grep -qs "Amazon Linux release 2 " /etc/system-release; then
			(
				set -x
				amazon-linux-extras install epel -y >/dev/null
			) || exit 1
		else
			(
				set -x
				yum -y -q install epel-release >/dev/null
			) || exiterr3
		fi
		(
			set -x
			yum -y -q install openvpn openssl ca-certificates tar $firewall >/dev/null 2>&1
		) || exiterr3
	elif [[ "$os" = "rhel" ]]; then
		(
			set -x
			yum -y -q install https://dl.fedoraproject.org/pub/epel/epel-release-latest-"$os_version".noarch.rpm >/dev/null
			yum -y -q install openvpn openssl ca-certificates tar $firewall >/dev/null 2>&1
		) || exiterr3
	elif [[ "$os" = "fedora" ]]; then
		(
			set -x
			dnf install -y openvpn openssl ca-certificates tar $firewall >/dev/null
		) || exiterr "'dnf install' failed."
	else
		# Else, OS must be openSUSE
		(
			set -x
			zypper install -y openvpn openssl ca-certificates tar $firewall >/dev/null
		) || exiterr4
	fi
	# If firewalld was just installed, enable it
	if [[ "$firewall" == "firewalld" ]]; then
		(
			set -x
			systemctl enable --now firewalld.service >/dev/null 2>&1
		)
	fi
}

remove_pkgs() {
	if [[ "$os" = "debian" || "$os" = "ubuntu" ]]; then
		(
			set -x
			rm -rf /etc/openvpn/server
			apt-get remove --purge -y openvpn >/dev/null
		)
	elif [[ "$os" = "openSUSE" ]]; then
		(
			set -x
			zypper remove -y openvpn >/dev/null
			rm -rf /etc/openvpn/server
		)
		rm -f /etc/openvpn/ipp.txt /etc/openvpn/ipp-fallback.txt \
			/etc/openvpn/server.conf /etc/openvpn/server-fallback.conf \
			/etc/openvpn/client-common.txt /etc/openvpn/tc.key \
			/etc/openvpn/crl.pem /etc/openvpn/ca.crt /etc/openvpn/ca.key \
			/etc/openvpn/server.crt /etc/openvpn/server.key /etc/openvpn/dh.pem
		[ -L /etc/openvpn/easy-rsa ] && rm -f /etc/openvpn/easy-rsa
	else
		# Else, OS must be CentOS, RHEL or Fedora
		(
			set -x
			yum -y -q remove openvpn >/dev/null
			rm -rf /etc/openvpn/server
		)
	fi
}

resolve_iptables_bins() {
	iptables_path=$(command -v iptables 2>/dev/null || true)
	ip6tables_path=$(command -v ip6tables 2>/dev/null || true)
	# nf_tables is not available as standard in OVZ kernels; prefer iptables-legacy there.
	if [[ $(systemd-detect-virt 2>/dev/null || true) == "openvz" ]] \
		&& [ -n "$iptables_path" ] \
		&& readlink -f "$iptables_path" | grep -q "nft" \
		&& hash iptables-legacy 2>/dev/null; then
		iptables_path=$(command -v iptables-legacy)
		ip6tables_path=$(command -v ip6tables-legacy 2>/dev/null || true)
	fi
}

detect_iptables_tcpmss_mode() {
	local ipt_bin="$1"
	local mss_val="$2"
	local probe_chain="OVPN_MSS_PROBE"
	local mss_min=$((mss_val + 1))

	if [ -z "$ipt_bin" ]; then
		echo none
		return 0
	fi
	"$ipt_bin" -w 5 -t mangle -N "$probe_chain" >/dev/null 2>&1 || {
		"$ipt_bin" -w 5 -t mangle -F "$probe_chain" >/dev/null 2>&1 || true
	}
	if "$ipt_bin" -w 5 -t mangle -A "$probe_chain" -p tcp --tcp-flags SYN,RST SYN \
		-m tcpmss --mss "${mss_min}:65535" -j TCPMSS --set-mss "$mss_val" >/dev/null 2>&1; then
		"$ipt_bin" -w 5 -t mangle -F "$probe_chain" >/dev/null 2>&1 || true
		"$ipt_bin" -w 5 -t mangle -X "$probe_chain" >/dev/null 2>&1 || true
		echo set-mss
		return 0
	fi
	if "$ipt_bin" -w 5 -t mangle -A "$probe_chain" -p tcp --tcp-flags SYN,RST SYN \
		-j TCPMSS --clamp-mss-to-pmtu >/dev/null 2>&1; then
		"$ipt_bin" -w 5 -t mangle -F "$probe_chain" >/dev/null 2>&1 || true
		"$ipt_bin" -w 5 -t mangle -X "$probe_chain" >/dev/null 2>&1 || true
		echo clamp
		return 0
	fi
	"$ipt_bin" -w 5 -t mangle -F "$probe_chain" >/dev/null 2>&1 || true
	"$ipt_bin" -w 5 -t mangle -X "$probe_chain" >/dev/null 2>&1 || true
	echo none
}

add_firewalld_instance_rules() {
	local inst_proto="$1"
	local inst_port="$2"
	local subnet_v4="$3"
	local subnet_v6="$4"
	local mss_v4_min=$((OVPN_TCP_MSS_V4 + 1))
	local mss_v6_min=$((OVPN_TCP_MSS_V6 + 1))

	firewall-cmd -q --add-port="$inst_port"/"$inst_proto"
	firewall-cmd -q --zone=trusted --add-source="$subnet_v4"/24
	firewall-cmd -q --permanent --add-port="$inst_port"/"$inst_proto"
	firewall-cmd -q --permanent --zone=trusted --add-source="$subnet_v4"/24
	firewall-cmd -q --direct --add-rule ipv4 nat POSTROUTING 0 -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE
	firewall-cmd -q --permanent --direct --add-rule ipv4 nat POSTROUTING 0 -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE
	# Clamp inner TCP MSS to prevent fragmentation across PPPoE (1492) and cellular (1420) links
	if firewall-cmd -q --direct --add-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null; then
		firewall-cmd -q --permanent --direct --add-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
		firewall-cmd -q --direct --add-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
		firewall-cmd -q --permanent --direct --add-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	elif firewall-cmd -q --direct --add-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null; then
		firewall-cmd -q --permanent --direct --add-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		firewall-cmd -q --direct --add-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		firewall-cmd -q --permanent --direct --add-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	fi
	if [[ -n "$ip6" ]]; then
		firewall-cmd -q --zone=trusted --add-source="$subnet_v6"/64
		firewall-cmd -q --permanent --zone=trusted --add-source="$subnet_v6"/64
		firewall-cmd -q --direct --add-rule ipv6 nat POSTROUTING 0 -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE
		firewall-cmd -q --permanent --direct --add-rule ipv6 nat POSTROUTING 0 -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE
		if firewall-cmd -q --direct --add-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null; then
			firewall-cmd -q --permanent --direct --add-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
			firewall-cmd -q --direct --add-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
			firewall-cmd -q --permanent --direct --add-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		elif firewall-cmd -q --direct --add-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null; then
			firewall-cmd -q --permanent --direct --add-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
			firewall-cmd -q --direct --add-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
			firewall-cmd -q --permanent --direct --add-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		fi
	fi
}

remove_firewalld_instance_rules() {
	local inst_proto="$1"
	local inst_port="$2"
	local subnet_v4="$3"
	local subnet_v6="$4"
	local has_v6="$5"
	local mss_v4_min=$((OVPN_TCP_MSS_V4 + 1))
	local mss_v6_min=$((OVPN_TCP_MSS_V6 + 1))

	firewall-cmd -q --remove-port="$inst_port"/"$inst_proto" 2>/dev/null || true
	firewall-cmd -q --zone=trusted --remove-source="$subnet_v4"/24 2>/dev/null || true
	firewall-cmd -q --permanent --remove-port="$inst_port"/"$inst_proto" 2>/dev/null || true
	firewall-cmd -q --permanent --zone=trusted --remove-source="$subnet_v4"/24 2>/dev/null || true
	firewall-cmd -q --direct --remove-rule ipv4 nat POSTROUTING 0 -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE 2>/dev/null || true
	firewall-cmd -q --permanent --direct --remove-rule ipv4 nat POSTROUTING 0 -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE 2>/dev/null || true
	firewall-cmd -q --direct --remove-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	firewall-cmd -q --permanent --direct --remove-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	firewall-cmd -q --direct --remove-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	firewall-cmd -q --permanent --direct --remove-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	firewall-cmd -q --direct --remove-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	firewall-cmd -q --permanent --direct --remove-rule ipv4 mangle FORWARD 0 -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	firewall-cmd -q --direct --remove-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	firewall-cmd -q --permanent --direct --remove-rule ipv4 mangle FORWARD 0 -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	if [ "$has_v6" = 1 ]; then
		firewall-cmd -q --zone=trusted --remove-source="$subnet_v6"/64 2>/dev/null || true
		firewall-cmd -q --permanent --zone=trusted --remove-source="$subnet_v6"/64 2>/dev/null || true
		firewall-cmd -q --direct --remove-rule ipv6 nat POSTROUTING 0 -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE 2>/dev/null || true
		firewall-cmd -q --permanent --direct --remove-rule ipv6 nat POSTROUTING 0 -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE 2>/dev/null || true
		firewall-cmd -q --direct --remove-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		firewall-cmd -q --permanent --direct --remove-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		firewall-cmd -q --direct --remove-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		firewall-cmd -q --permanent --direct --remove-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		firewall-cmd -q --direct --remove-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		firewall-cmd -q --permanent --direct --remove-rule ipv6 mangle FORWARD 0 -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		firewall-cmd -q --direct --remove-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		firewall-cmd -q --permanent --direct --remove-rule ipv6 mangle FORWARD 0 -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	fi
}

append_iptables_instance_unit_rules() {
	local unit_file="$1"
	local inst_proto="$2"
	local inst_port="$3"
	local subnet_v4="$4"
	local subnet_v6="$5"
	local mss_mode_v4="$6"
	local mss_mode_v6="$7"
	local mss_v4_min=$((OVPN_TCP_MSS_V4 + 1))
	local mss_v6_min=$((OVPN_TCP_MSS_V6 + 1))

cat >> "$unit_file" <<EOF
ExecStart=$iptables_path -w 5 -t nat -A POSTROUTING -s $subnet_v4/24 ! -d $subnet_v4/24 -j MASQUERADE
ExecStart=$iptables_path -w 5 -I INPUT -p $inst_proto --dport $inst_port -j ACCEPT
ExecStart=$iptables_path -w 5 -I FORWARD -s $subnet_v4/24 -j ACCEPT
ExecStop=$iptables_path -w 5 -t nat -D POSTROUTING -s $subnet_v4/24 ! -d $subnet_v4/24 -j MASQUERADE
ExecStop=$iptables_path -w 5 -D INPUT -p $inst_proto --dport $inst_port -j ACCEPT
ExecStop=$iptables_path -w 5 -D FORWARD -s $subnet_v4/24 -j ACCEPT
EOF
	if [ "$mss_mode_v4" = "set-mss" ]; then
cat >> "$unit_file" <<EOF
ExecStart=$iptables_path -w 5 -t mangle -A FORWARD -s $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v4_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V4
ExecStart=$iptables_path -w 5 -t mangle -A FORWARD -d $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v4_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V4
ExecStop=$iptables_path -w 5 -t mangle -D FORWARD -s $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v4_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V4
ExecStop=$iptables_path -w 5 -t mangle -D FORWARD -d $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v4_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V4
EOF
	elif [ "$mss_mode_v4" = "clamp" ]; then
cat >> "$unit_file" <<EOF
ExecStart=$iptables_path -w 5 -t mangle -A FORWARD -s $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ExecStart=$iptables_path -w 5 -t mangle -A FORWARD -d $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ExecStop=$iptables_path -w 5 -t mangle -D FORWARD -s $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ExecStop=$iptables_path -w 5 -t mangle -D FORWARD -d $subnet_v4/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
EOF
	fi
	if [[ -n "$ip6" ]] && [ -n "$ip6tables_path" ]; then
cat >> "$unit_file" <<EOF
ExecStart=$ip6tables_path -w 5 -t nat -A POSTROUTING -s $subnet_v6/64 ! -d $subnet_v6/64 -j MASQUERADE
ExecStart=$ip6tables_path -w 5 -I FORWARD -s $subnet_v6/64 -j ACCEPT
ExecStop=$ip6tables_path -w 5 -t nat -D POSTROUTING -s $subnet_v6/64 ! -d $subnet_v6/64 -j MASQUERADE
ExecStop=$ip6tables_path -w 5 -D FORWARD -s $subnet_v6/64 -j ACCEPT
EOF
		if [ "$mss_mode_v6" = "set-mss" ]; then
cat >> "$unit_file" <<EOF
ExecStart=$ip6tables_path -w 5 -t mangle -A FORWARD -s $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v6_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V6
ExecStart=$ip6tables_path -w 5 -t mangle -A FORWARD -d $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v6_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V6
ExecStop=$ip6tables_path -w 5 -t mangle -D FORWARD -s $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v6_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V6
ExecStop=$ip6tables_path -w 5 -t mangle -D FORWARD -d $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss ${mss_v6_min}:65535 -j TCPMSS --set-mss $OVPN_TCP_MSS_V6
EOF
		elif [ "$mss_mode_v6" = "clamp" ]; then
cat >> "$unit_file" <<EOF
ExecStart=$ip6tables_path -w 5 -t mangle -A FORWARD -s $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ExecStart=$ip6tables_path -w 5 -t mangle -A FORWARD -d $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ExecStop=$ip6tables_path -w 5 -t mangle -D FORWARD -s $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
ExecStop=$ip6tables_path -w 5 -t mangle -D FORWARD -d $subnet_v6/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
EOF
		fi
	fi
}

apply_iptables_instance_live() {
	local inst_proto="$1"
	local inst_port="$2"
	local subnet_v4="$3"
	local subnet_v6="$4"
	local mss_mode_v4="$5"
	local mss_mode_v6="$6"
	local mss_v4_min=$((OVPN_TCP_MSS_V4 + 1))
	local mss_v6_min=$((OVPN_TCP_MSS_V6 + 1))

	[ -z "$iptables_path" ] && return 0
	"$iptables_path" -w 5 -t nat -C POSTROUTING -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE 2>/dev/null \
		|| "$iptables_path" -w 5 -t nat -A POSTROUTING -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE 2>/dev/null || true
	"$iptables_path" -w 5 -C INPUT -p "$inst_proto" --dport "$inst_port" -j ACCEPT 2>/dev/null \
		|| "$iptables_path" -w 5 -I INPUT -p "$inst_proto" --dport "$inst_port" -j ACCEPT 2>/dev/null || true
	"$iptables_path" -w 5 -C FORWARD -s "$subnet_v4"/24 -j ACCEPT 2>/dev/null \
		|| "$iptables_path" -w 5 -I FORWARD -s "$subnet_v4"/24 -j ACCEPT 2>/dev/null || true
	"$iptables_path" -w 5 -C FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
		|| "$iptables_path" -w 5 -I FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
	if [ "$mss_mode_v4" = "set-mss" ]; then
		"$iptables_path" -w 5 -t mangle -C FORWARD -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null \
			|| "$iptables_path" -w 5 -t mangle -A FORWARD -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
		"$iptables_path" -w 5 -t mangle -C FORWARD -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null \
			|| "$iptables_path" -w 5 -t mangle -A FORWARD -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	elif [ "$mss_mode_v4" = "clamp" ]; then
		"$iptables_path" -w 5 -t mangle -C FORWARD -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null \
			|| "$iptables_path" -w 5 -t mangle -A FORWARD -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		"$iptables_path" -w 5 -t mangle -C FORWARD -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null \
			|| "$iptables_path" -w 5 -t mangle -A FORWARD -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	fi
	if [[ -n "$ip6" ]] && [ -n "$ip6tables_path" ]; then
		"$ip6tables_path" -w 5 -t nat -C POSTROUTING -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE 2>/dev/null \
			|| "$ip6tables_path" -w 5 -t nat -A POSTROUTING -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE 2>/dev/null || true
		"$ip6tables_path" -w 5 -C FORWARD -s "$subnet_v6"/64 -j ACCEPT 2>/dev/null \
			|| "$ip6tables_path" -w 5 -I FORWARD -s "$subnet_v6"/64 -j ACCEPT 2>/dev/null || true
		"$ip6tables_path" -w 5 -C FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
			|| "$ip6tables_path" -w 5 -I FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
		if [ "$mss_mode_v6" = "set-mss" ]; then
			"$ip6tables_path" -w 5 -t mangle -C FORWARD -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null \
				|| "$ip6tables_path" -w 5 -t mangle -A FORWARD -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
			"$ip6tables_path" -w 5 -t mangle -C FORWARD -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null \
				|| "$ip6tables_path" -w 5 -t mangle -A FORWARD -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		elif [ "$mss_mode_v6" = "clamp" ]; then
			"$ip6tables_path" -w 5 -t mangle -C FORWARD -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null \
				|| "$ip6tables_path" -w 5 -t mangle -A FORWARD -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
			"$ip6tables_path" -w 5 -t mangle -C FORWARD -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null \
				|| "$ip6tables_path" -w 5 -t mangle -A FORWARD -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		fi
	fi
}

delete_iptables_instance_live() {
	local inst_proto="$1"
	local inst_port="$2"
	local subnet_v4="$3"
	local subnet_v6="$4"
	local mss_v4_min=$((OVPN_TCP_MSS_V4 + 1))
	local mss_v6_min=$((OVPN_TCP_MSS_V6 + 1))

	[ -z "$iptables_path" ] && return 0
	"$iptables_path" -w 5 -t nat -D POSTROUTING -s "$subnet_v4"/24 ! -d "$subnet_v4"/24 -j MASQUERADE 2>/dev/null || true
	"$iptables_path" -w 5 -D INPUT -p "$inst_proto" --dport "$inst_port" -j ACCEPT 2>/dev/null || true
	"$iptables_path" -w 5 -D FORWARD -s "$subnet_v4"/24 -j ACCEPT 2>/dev/null || true
	"$iptables_path" -w 5 -t mangle -D FORWARD -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	"$iptables_path" -w 5 -t mangle -D FORWARD -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v4_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V4" 2>/dev/null || true
	"$iptables_path" -w 5 -t mangle -D FORWARD -s "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	"$iptables_path" -w 5 -t mangle -D FORWARD -d "$subnet_v4"/24 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	if [ -n "$ip6tables_path" ]; then
		"$ip6tables_path" -w 5 -t nat -D POSTROUTING -s "$subnet_v6"/64 ! -d "$subnet_v6"/64 -j MASQUERADE 2>/dev/null || true
		"$ip6tables_path" -w 5 -D FORWARD -s "$subnet_v6"/64 -j ACCEPT 2>/dev/null || true
		"$ip6tables_path" -w 5 -t mangle -D FORWARD -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		"$ip6tables_path" -w 5 -t mangle -D FORWARD -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -m tcpmss --mss "${mss_v6_min}:65535" -j TCPMSS --set-mss "$OVPN_TCP_MSS_V6" 2>/dev/null || true
		"$ip6tables_path" -w 5 -t mangle -D FORWARD -s "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
		"$ip6tables_path" -w 5 -t mangle -D FORWARD -d "$subnet_v6"/64 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
	fi
}

create_firewall_rules() {
	local unit_file="/etc/systemd/system/openvpn-iptables.service"
	local mss_mode_v4
	local mss_mode_v6="none"

	if systemctl is-active --quiet firewalld.service 2>/dev/null; then
		add_firewalld_instance_rules "$protocol" "$port" "$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6"
		if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
			add_firewalld_instance_rules "$fallback_protocol" "$fallback_port" "$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6"
		fi
		return 0
	fi

	resolve_iptables_bins
	if [ -z "$iptables_path" ]; then
		echo "Error: Neither firewalld nor iptables is available." >&2
		return 1
	fi
	mss_mode_v4=$(detect_iptables_tcpmss_mode "$iptables_path" "$OVPN_TCP_MSS_V4")
	if [[ -n "$ip6" ]] && [ -n "$ip6tables_path" ]; then
		mss_mode_v6=$(detect_iptables_tcpmss_mode "$ip6tables_path" "$OVPN_TCP_MSS_V6")
	fi

	# Stop previous rules before rewriting unit so --optimize stays idempotent
	if is_systemd_running && [ -f "$unit_file" ]; then
		systemctl stop openvpn-iptables.service >/dev/null 2>&1 || true
	fi

	mkdir -p /etc/systemd/system
cat > "$unit_file" <<EOF
[Unit]
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=$iptables_path -w 5 -I FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT
ExecStop=$iptables_path -w 5 -D FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT
EOF
	if [[ -n "$ip6" ]] && [ -n "$ip6tables_path" ]; then
cat >> "$unit_file" <<EOF
ExecStart=$ip6tables_path -w 5 -I FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT
ExecStop=$ip6tables_path -w 5 -D FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT
EOF
	fi
	append_iptables_instance_unit_rules "$unit_file" "$protocol" "$port" "$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6" "$mss_mode_v4" "$mss_mode_v6"
	if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
		append_iptables_instance_unit_rules "$unit_file" "$fallback_protocol" "$fallback_port" "$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6" "$mss_mode_v4" "$mss_mode_v6"
	fi
cat >> "$unit_file" <<'EOF'
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
	if is_systemd_running; then
		(
			set -x
			systemctl daemon-reload >/dev/null 2>&1 || true
			systemctl enable --now openvpn-iptables.service >/dev/null 2>&1
		) || return 1
	else
		apply_iptables_instance_live "$protocol" "$port" "$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6" "$mss_mode_v4" "$mss_mode_v6"
		if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
			apply_iptables_instance_live "$fallback_protocol" "$fallback_port" "$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6" "$mss_mode_v4" "$mss_mode_v6"
		fi
	fi
}

remove_selinux_port() {
	local p_proto="$1"
	local p_port="$2"
	if sestatus 2>/dev/null | grep "Current mode" | grep -q "enforcing" && [[ "$p_port" != 1194 ]]; then
		semanage port -d -t openvpn_port_t -p "$p_proto" "$p_port" 2>/dev/null || true
	fi
}

remove_firewall_rules() {
	local raw_proto
	local fb_raw_proto
	local fb_proto=""
	local fb_port=""
	local has_v6=0

	port=$(grep '^port ' "$OVPN_CONF" | awk '{print $2; exit}')
	raw_proto=$(grep '^proto ' "$OVPN_CONF" | awk '{print $2; exit}')
	protocol=$(normalize_protocol "$raw_proto" 2>/dev/null || echo "$raw_proto")
	grep -qs "^server-ipv6 " "$OVPN_CONF" && has_v6=1

	if [ -e "$OVPN_FALLBACK_CONF" ]; then
		fb_port=$(grep '^port ' "$OVPN_FALLBACK_CONF" | awk '{print $2; exit}')
		fb_raw_proto=$(grep '^proto ' "$OVPN_FALLBACK_CONF" | awk '{print $2; exit}')
		fb_proto=$(normalize_protocol "$fb_raw_proto" 2>/dev/null || echo "$fb_raw_proto")
	fi

	if systemctl is-active --quiet firewalld.service 2>/dev/null; then
		remove_firewalld_instance_rules "$protocol" "$port" "$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6" "$has_v6"
		if [ -n "$fb_proto" ] && [ -n "$fb_port" ]; then
			remove_firewalld_instance_rules "$fb_proto" "$fb_port" "$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6" "$has_v6"
		fi
	else
		if is_systemd_running; then
			systemctl disable --now openvpn-iptables.service 2>/dev/null || true
		else
			resolve_iptables_bins
			delete_iptables_instance_live "$protocol" "$port" "$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6"
			if [ -n "$fb_proto" ] && [ -n "$fb_port" ]; then
				delete_iptables_instance_live "$fb_proto" "$fb_port" "$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6"
			fi
			if [ -n "$iptables_path" ]; then
				"$iptables_path" -w 5 -D FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
			fi
			if [ -n "$ip6tables_path" ]; then
				"$ip6tables_path" -w 5 -D FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
			fi
		fi
		rm -f /etc/systemd/system/openvpn-iptables.service
		if is_systemd_running; then
			systemctl daemon-reload >/dev/null 2>&1 || true
		fi
	fi
	remove_selinux_port "$protocol" "$port"
	if [ -n "$fb_proto" ] && [ -n "$fb_port" ]; then
		remove_selinux_port "$fb_proto" "$fb_port"
	fi
}

install_easyrsa() {
	# Get easy-rsa
	easy_rsa_url='https://github.com/OpenVPN/easy-rsa/releases/download/v3.2.6/EasyRSA-3.2.6.tgz'
	mkdir -p /etc/openvpn/server/easy-rsa/
	{ wget -t 3 -T 30 -qO- "$easy_rsa_url" 2>/dev/null || curl -m 30 -sL "$easy_rsa_url" ; } | tar xz -C /etc/openvpn/server/easy-rsa/ --strip-components 1 2>/dev/null
	if [ ! -f /etc/openvpn/server/easy-rsa/easyrsa ]; then
		exiterr "Failed to download EasyRSA from $easy_rsa_url."
	fi
	chown -R root:root /etc/openvpn/server/easy-rsa/
}

detect_openvpn_capabilities() {
	local ver_line
	local ver_str

	ovpn_major=2
	ovpn_minor=5
	ovpn_supports_data_ciphers=1
	ovpn_supports_genkey_tlscrypt=1
	ovpn_supports_tls_groups=0
	ovpn_supports_chacha20=0

	if ! hash openvpn 2>/dev/null; then
		return 0
	fi
	ver_line=$(openvpn --version 2>/dev/null | head -n 1 || true)
	ver_str=$(printf '%s\n' "$ver_line" | grep -oE '[0-9]+\.[0-9]+' | head -n 1 || true)
	if [[ "$ver_str" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
		ovpn_major="${BASH_REMATCH[1]}"
		ovpn_minor="${BASH_REMATCH[2]}"
	fi
	if [ "$ovpn_major" -lt 2 ] || { [ "$ovpn_major" -eq 2 ] && [ "$ovpn_minor" -lt 5 ]; }; then
		ovpn_supports_data_ciphers=0
		ovpn_supports_genkey_tlscrypt=0
	fi
	if [ "$ovpn_major" -gt 2 ] || { [ "$ovpn_major" -eq 2 ] && [ "$ovpn_minor" -ge 6 ]; }; then
		ovpn_supports_tls_groups=1
	fi
	if [ "$ovpn_supports_data_ciphers" = 1 ] \
		&& openvpn --show-ciphers 2>/dev/null | grep -qi 'CHACHA20-POLY1305'; then
		ovpn_supports_chacha20=1
	fi
}

get_server_data_ciphers() {
	if [ "$ovpn_supports_chacha20" = 1 ]; then
		echo "AES-128-GCM:CHACHA20-POLY1305:AES-256-GCM"
	else
		echo "AES-128-GCM:AES-256-GCM"
	fi
}

create_pki_and_certs() {
	detect_openvpn_capabilities
	cd "$OVPN_DIR/easy-rsa/" || exit 1
	# Use ECDSA (prime256v1) for compact certificates and faster cross-Pacific handshakes
cat > "$OVPN_DIR/easy-rsa/vars" <<'EOF'
set_var EASYRSA_ALGO     "ec"
set_var EASYRSA_CURVE    "prime256v1"
set_var EASYRSA_DIGEST   "sha256"
EOF
	(
		set -x
		# Create the PKI, set up the CA and the server and client certificates
		./easyrsa --batch init-pki >/dev/null
		./easyrsa --batch build-ca nopass >/dev/null 2>&1
		./easyrsa --batch --days=3650 build-server-full server nopass >/dev/null 2>&1
		./easyrsa --batch --days=3650 build-client-full "$client" nopass >/dev/null 2>&1
		./easyrsa --batch --days=3650 gen-crl >/dev/null 2>&1
	)
	# Move the stuff we need
	cp pki/ca.crt pki/private/ca.key pki/issued/server.crt pki/private/server.key pki/crl.pem "$OVPN_DIR"
	# CRL is read with each client connection, while OpenVPN is dropped to nobody
	chown nobody:"$group_name" "$OVPN_DIR/crl.pem"
	# Without +x in the directory, OpenVPN can't run a stat() on the CRL file
	chmod o+x "$OVPN_DIR/"
	(
		set -x
		# Generate key for tls-crypt
		if [ "$ovpn_supports_genkey_tlscrypt" = 1 ]; then
			openvpn --genkey tls-crypt "$OVPN_DIR/tc.key" >/dev/null
		else
			openvpn --genkey --secret "$OVPN_DIR/tc.key" >/dev/null
		fi
	)
	chmod 600 "$OVPN_DIR/tc.key"
}

write_dns_config() {
	local target_conf="$1"
	local resolv_conf
	local line

	if [ -n "${custom_dns_push_lines:-}" ]; then
		printf '%s\n' "$custom_dns_push_lines" >> "$target_conf"
		return 0
	fi
	case "$dns" in
		1)
			# Locate the proper resolv.conf (needed for systemd-resolved)
			if grep '^nameserver' "/etc/resolv.conf" | grep -qv '127.0.0.53' ; then
				resolv_conf="/etc/resolv.conf"
			else
				resolv_conf="/run/systemd/resolve/resolv.conf"
			fi
			# Obtain the resolvers from resolv.conf and use them for OpenVPN
			grep -v '^#\|^;' "$resolv_conf" | grep '^nameserver' | grep -v '127.0.0.53' | grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}' | while IFS= read -r line; do
				echo "push \"dhcp-option DNS $line\"" >> "$target_conf"
			done
		;;
		2|"")
			echo 'push "dhcp-option DNS 8.8.8.8"' >> "$target_conf"
			echo 'push "dhcp-option DNS 8.8.4.4"' >> "$target_conf"
		;;
		3)
			echo 'push "dhcp-option DNS 1.1.1.1"' >> "$target_conf"
			echo 'push "dhcp-option DNS 1.0.0.1"' >> "$target_conf"
		;;
		4)
			echo 'push "dhcp-option DNS 208.67.222.222"' >> "$target_conf"
			echo 'push "dhcp-option DNS 208.67.220.220"' >> "$target_conf"
		;;
		5)
			echo 'push "dhcp-option DNS 9.9.9.9"' >> "$target_conf"
			echo 'push "dhcp-option DNS 149.112.112.112"' >> "$target_conf"
		;;
		6)
			echo 'push "dhcp-option DNS 94.140.14.14"' >> "$target_conf"
			echo 'push "dhcp-option DNS 94.140.15.15"' >> "$target_conf"
		;;
		7)
			echo "push \"dhcp-option DNS $dns1\"" >> "$target_conf"
			if [ -n "$dns2" ]; then
				echo "push \"dhcp-option DNS $dns2\"" >> "$target_conf"
			fi
		;;
	esac
}

write_server_instance_conf() {
	local target_conf="$1"
	local bind_ip="$2"
	local inst_proto="$3"
	local inst_port="$4"
	local subnet_v4="$5"
	local subnet_v6="$6"
	local ipp_file="$7"
	local dh_mode="$8"
	local cipher_list

	cipher_list=$(get_server_data_ciphers)
cat > "$target_conf" <<EOF
local $bind_ip
port $inst_port
proto $inst_proto
dev tun
ca ca.crt
cert server.crt
key server.key
dh $dh_mode
EOF
	if [ "$ovpn_supports_tls_groups" = 1 ]; then
		echo "tls-groups X25519:prime256v1" >> "$target_conf"
	else
		echo "ecdh-curve prime256v1" >> "$target_conf"
	fi
cat >> "$target_conf" <<EOF
tls-version-min 1.2
auth SHA256
tls-crypt tc.key
topology subnet
server $subnet_v4 255.255.255.0
EOF
	# IPv6
	if [[ -z "$ip6" ]]; then
		echo 'push "block-ipv6"' >> "$target_conf"
		echo "push \"ifconfig-ipv6 ${subnet_v6}2/64 ${subnet_v6}1\"" >> "$target_conf"
	else
		echo "server-ipv6 ${subnet_v6}/64" >> "$target_conf"
	fi
	echo 'push "redirect-gateway def1 ipv6 bypass-dhcp"' >> "$target_conf"
	echo "ifconfig-pool-persist $ipp_file" >> "$target_conf"
	write_dns_config "$target_conf"
	echo 'push "block-outside-dns"' >> "$target_conf"
	# 45s client keepalive timeout accelerates recovery on dropped cross-Pacific flows
cat >> "$target_conf" <<EOF
keepalive 10 45
hand-window 60
EOF
	if [ "$ovpn_supports_data_ciphers" = 1 ]; then
cat >> "$target_conf" <<EOF
data-ciphers $cipher_list
data-ciphers-fallback AES-128-GCM
EOF
	else
cat >> "$target_conf" <<'EOF'
ncp-ciphers AES-128-GCM:AES-256-GCM
cipher AES-128-GCM
EOF
	fi
cat >> "$target_conf" <<EOF
user nobody
group $group_name
persist-key
persist-tun
verb 3
mute 20
crl-verify crl.pem
EOF
	if [[ "$inst_proto" = "tcp" ]]; then
cat >> "$target_conf" <<'EOF'
tcp-nodelay
tcp-queue-limit 256
txqueuelen 1000
EOF
	else
		# Linux does not auto-tune UDP socket buffers; allocate 1 MiB for high-RTT bursts
cat >> "$target_conf" <<'EOF'
fast-io
mssfix 1320
replay-window 256 30
txqueuelen 1000
sndbuf 1048576
rcvbuf 1048576
mute-replay-warnings
explicit-exit-notify 1
EOF
	fi
}

create_server_config() {
	detect_openvpn_capabilities
	write_server_instance_conf "$OVPN_CONF" "$ip" "$protocol" "$port" \
		"$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6" "ipp.txt" "none"
	if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
		write_server_instance_conf "$OVPN_FALLBACK_CONF" "$ip" "$fallback_protocol" "$fallback_port" \
			"$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6" "ipp-fallback.txt" "none"
	fi
}

get_export_dir() {
	export_to_home_dir=0
	export_dir=~/
	if [ -n "$SUDO_USER" ] && getent group "$SUDO_USER" >/dev/null 2>&1; then
		user_home_dir=$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)
		if [ -d "$user_home_dir" ] && [ "$user_home_dir" != "/" ]; then
			export_dir="$user_home_dir/"
			export_to_home_dir=1
		fi
	fi
}

new_client() {
	get_export_dir
	# Generates the custom client.ovpn
	{
	cat "$OVPN_CLIENT_COMMON"
	echo "<ca>"
	cat "$OVPN_DIR/easy-rsa/pki/ca.crt"
	echo "</ca>"
	echo "<cert>"
	sed -ne '/BEGIN CERTIFICATE/,$ p' "$OVPN_DIR/easy-rsa/pki/issued/$client.crt"
	echo "</cert>"
	echo "<key>"
	cat "$OVPN_DIR/easy-rsa/pki/private/$client.key"
	echo "</key>"
	echo "<tls-crypt>"
	sed -ne '/BEGIN OpenVPN Static key/,$ p' "$OVPN_DIR/tc.key"
	echo "</tls-crypt>"
	} > "$export_dir$client".ovpn
	if [ "$export_to_home_dir" = 1 ]; then
		chown "$SUDO_USER:$SUDO_USER" "$export_dir$client".ovpn
	fi
	chmod 600 "$export_dir$client".ovpn
}

get_sysctl_buffer_max() {
	local mem_kb="${OVPN_MEM_TOTAL_KB:-}"
	if [ -z "$mem_kb" ] && [ -r /proc/meminfo ]; then
		mem_kb=$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || true)
	fi
	# Cap buffers at 16 MiB on <1 GiB VPSes to prevent memory exhaustion; 32 MiB otherwise
	if [[ "$mem_kb" =~ ^[0-9]+$ ]] && [ "$mem_kb" -lt 1048576 ]; then
		echo 16777216
	else
		echo 33554432
	fi
}

detect_bbr_available() {
	modprobe -q tcp_bbr 2>/dev/null || true
	[ -r /proc/sys/net/ipv4/tcp_available_congestion_control ] \
		&& grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null
}

detect_preferred_qdisc() {
	modprobe -q sch_fq 2>/dev/null || true
	if sysctl -w net.core.default_qdisc=fq >/dev/null 2>&1 \
		|| [ "$(sysctl -n net.core.default_qdisc 2>/dev/null || true)" = "fq" ]; then
		echo fq
	else
		echo fq_codel
	fi
}

apply_egress_qdisc() {
	local target_qdisc="$1"
	local default_iface
	local current_qdisc

	if ! hash tc 2>/dev/null || ! hash ip 2>/dev/null; then
		return 0
	fi
	default_iface=$(ip -4 route show default 2>/dev/null | awk '/default/ {for (i=1; i<=NF; i++) if ($i == "dev") {print $(i+1); exit}}')
	if [ -z "$default_iface" ]; then
		return 0
	fi
	current_qdisc=$(tc qdisc show dev "$default_iface" 2>/dev/null | awk 'NR==1 {print $2}')
	# Preserve multi-queue (mq) scaling on cloud NICs; on single-queue fq raise flow_limit
	# from default 100p to 2000p so single-flow high-BDP VPN bursts do not trigger flows_plimit drops.
	if [ "$current_qdisc" = "mq" ] \
		&& [ "$(sysctl -n net.core.default_qdisc 2>/dev/null || true)" = "$target_qdisc" ]; then
		tc qdisc replace dev "$default_iface" root mq 2>/dev/null || true
	elif [ "$target_qdisc" = "fq" ]; then
		tc qdisc replace dev "$default_iface" root fq flow_limit 2000 2>/dev/null \
			|| tc qdisc replace dev "$default_iface" root fq 2>/dev/null || true
	else
		tc qdisc replace dev "$default_iface" root "$target_qdisc" 2>/dev/null || true
	fi
}

write_sysctl_optimize_conf() {
	local conf_opt="$1"
	local enable_bbr="$2"
	local target_qdisc="$3"
	local buf_max

	buf_max=$(get_sysctl_buffer_max)
cat > "$conf_opt" <<EOF
# Cross-Pacific high-RTT OpenVPN performance and stability tuning
net.core.rmem_default = 262144
net.core.wmem_default = 262144
net.core.rmem_max = $buf_max
net.core.wmem_max = $buf_max
net.core.netdev_max_backlog = 16384
net.core.somaxconn = 4096
net.ipv4.tcp_rmem = 4096 131072 $buf_max
net.ipv4.tcp_wmem = 4096 65536 $buf_max
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_timestamps = 1
net.ipv4.tcp_sack = 1
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_notsent_lowat = 262144
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_keepalive_time = 60
net.ipv4.tcp_keepalive_intvl = 15
net.ipv4.tcp_keepalive_probes = 4
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_max_syn_backlog = 4096
net.ipv4.tcp_syncookies = 1
EOF
	if [ "$enable_bbr" = 1 ]; then
cat >> "$conf_opt" <<EOF
net.core.default_qdisc = $target_qdisc
net.ipv4.tcp_congestion_control = bbr
EOF
	fi
}

update_sysctl() {
	local sc_dir="${SYSCTL_DIR:-/etc/sysctl.d}"
	local conf_fwd="$sc_dir/99-openvpn-forward.conf"
	local conf_opt="$sc_dir/99-openvpn-optimize.conf"
	local enable_bbr=0
	local target_qdisc="fq"

	mkdir -p "$sc_dir"
	# Enable net.ipv4.ip_forward for the system
	echo 'net.ipv4.ip_forward=1' > "$conf_fwd"
	if [[ -n "$ip6" ]]; then
		# Enable net.ipv6.conf.all.forwarding for the system
		echo "net.ipv6.conf.all.forwarding=1" >> "$conf_fwd"
	fi
	if detect_bbr_available; then
		enable_bbr=1
		target_qdisc=$(detect_preferred_qdisc)
	fi
	write_sysctl_optimize_conf "$conf_opt" "$enable_bbr" "$target_qdisc"
	# Apply sysctl settings (ignore read-only keys inside restricted containers)
	sysctl -e -q -p "$conf_fwd" 2>/dev/null || true
	sysctl -e -q -p "$conf_opt" 2>/dev/null || true
	if [ "$enable_bbr" = 1 ]; then
		apply_egress_qdisc "$target_qdisc"
	fi
}

update_rclocal() {
	ipt_cmd="systemctl restart openvpn-iptables.service"
	if ! grep -qs "$ipt_cmd" /etc/rc.local; then
		if [ ! -f /etc/rc.local ]; then
			echo '#!/bin/sh' > /etc/rc.local
		else
			if [ "$os" = "ubuntu" ] || [ "$os" = "debian" ]; then
				sed --follow-symlinks -i '/^exit 0/d' /etc/rc.local
			fi
		fi
cat >> /etc/rc.local <<EOF

$ipt_cmd
EOF
		if [ "$os" = "ubuntu" ] || [ "$os" = "debian" ]; then
			echo "exit 0" >> /etc/rc.local
		fi
		chmod +x /etc/rc.local
	fi
}

register_selinux_port() {
	local p_proto="$1"
	local p_port="$2"

	if [ "$p_port" = "1194" ]; then
		return 0
	fi
	# Use -m fallback because standard ports like tcp/443 are pre-assigned (e.g. http_port_t)
	semanage port -a -t openvpn_port_t -p "$p_proto" "$p_port" 2>/dev/null \
		|| semanage port -m -t openvpn_port_t -p "$p_proto" "$p_port"
}

update_selinux() {
	local need_selinux=0

	if ! sestatus 2>/dev/null | grep "Current mode" | grep -q "enforcing"; then
		return 0
	fi
	if [ "$port" != "1194" ] || { [ -n "$fallback_port" ] && [ "$fallback_port" != "1194" ]; }; then
		need_selinux=1
	fi
	if [ "$need_selinux" = 0 ]; then
		return 0
	fi
	if ! hash semanage 2>/dev/null; then
		if [[ "$os_version" -eq 7 ]]; then
			(
				set -x
				yum -y -q install policycoreutils-python >/dev/null
			) || return 1
		else
			(
				set -x
				dnf install -y policycoreutils-python-utils >/dev/null
			) || return 1
		fi
	fi
	register_selinux_port "$protocol" "$port" || return 1
	if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
		register_selinux_port "$fallback_protocol" "$fallback_port" || return 1
	fi
	return 0
}

write_client_common() {
	local target_file="$1"
	local remote_host="$2"
	local prim_proto="$3"
	local prim_port="$4"
	local fb_proto="$5"
	local fb_port="$6"
	local client_ciphers

	client_ciphers=$(get_server_data_ciphers)
	if [ -z "$fb_proto" ]; then
cat > "$target_file" <<EOF
client
dev tun
proto $prim_proto
remote $remote_host $prim_port
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
tls-version-min 1.2
auth SHA256
ignore-unknown-option block-outside-dns block-ipv6 data-ciphers connect-retry connect-timeout hand-window mssfix explicit-exit-notify sndbuf rcvbuf
data-ciphers $client_ciphers
connect-retry 2 15
connect-timeout 15
hand-window 60
mute-replay-warnings
EOF
		if [ "$prim_proto" = "udp" ]; then
cat >> "$target_file" <<'EOF'
mssfix 1320
explicit-exit-notify 1
sndbuf 524288
rcvbuf 524288
EOF
		fi
		echo "verb 3" >> "$target_file"
	else
cat > "$target_file" <<EOF
client
dev tun
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
tls-version-min 1.2
auth SHA256
ignore-unknown-option block-outside-dns block-ipv6 data-ciphers connect-retry connect-timeout hand-window mssfix explicit-exit-notify
data-ciphers $client_ciphers
hand-window 60
mute-replay-warnings
verb 3

<connection>
proto $prim_proto
remote $remote_host $prim_port
connect-retry 2 15
connect-timeout 15
EOF
		if [ "$prim_proto" = "udp" ]; then
cat >> "$target_file" <<'EOF'
mssfix 1320
explicit-exit-notify 1
EOF
		fi
cat >> "$target_file" <<EOF
</connection>

<connection>
proto $fb_proto
remote $remote_host $fb_port
connect-retry 2 15
connect-timeout 15
EOF
		if [ "$fb_proto" = "udp" ]; then
cat >> "$target_file" <<'EOF'
mssfix 1320
explicit-exit-notify 1
EOF
		fi
		echo "</connection>" >> "$target_file"
	fi
}

create_client_common() {
	local remote_host="$ip"
	# If the server is behind NAT or uses an FQDN, emit that endpoint for clients
	[[ -n "$public_ip" ]] && remote_host="$public_ip"
	write_client_common "$OVPN_CLIENT_COMMON" "$remote_host" "$protocol" "$port" \
		"$fallback_protocol" "$fallback_port"
}

sync_opensuse_symlinks() {
	local f
	[ "$os" = "openSUSE" ] || return 0
	# Link only regular files so directory symlinks like easy-rsa never recurse
	for f in "$OVPN_DIR"/*; do
		[ -f "$f" ] && ln -sf "$f" /etc/openvpn/ >/dev/null 2>&1
	done
}

start_openvpn_service() {
	local primary_svc
	local fallback_svc

	primary_svc=$(get_service_name "server")
	sync_opensuse_symlinks
	if is_systemd_running; then
		(
			set -x
			systemctl enable --now "$primary_svc" >/dev/null 2>&1
		)
		if [ -e "$OVPN_FALLBACK_CONF" ]; then
			fallback_svc=$(get_service_name "server-fallback")
			(
				set -x
				systemctl enable --now "$fallback_svc" >/dev/null 2>&1
			)
		fi
	fi
}

finish_setup() {
	local prim_proto_text
	local fb_proto_text

	prim_proto_text=$(get_protocol_text "$protocol")
	echo
	echo "Finished!"
	echo
	echo "Primary listener: $prim_proto_text/$port"
	if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
		fb_proto_text=$(get_protocol_text "$fallback_protocol")
		echo "Fallback listener: $fb_proto_text/$fallback_port (ensure both ports are open in cloud firewall)"
	fi
	echo "The client configuration is available in: $export_dir$client.ovpn"
	echo "New clients can be added by running this script again."
	echo "Run 'sudo bash $0 --diagnose' to verify kernel and OpenVPN tuning."
}

select_menu_option() {
	echo
	echo "OpenVPN is already installed."
	echo
	echo "Select an option:"
	echo "   1) Add a new client"
	echo "   2) Export config for an existing client"
	echo "   3) List existing clients"
	echo "   4) Revoke an existing client"
	echo "   5) Remove OpenVPN"
	echo "   6) Apply/update performance & stability optimizations"
	echo "   7) Run health & tuning diagnostics"
	echo "   8) Exit"
	read -rp "Option: " option
	until [[ "$option" =~ ^[1-8]$ ]]; do
		echo "$option: invalid selection."
		read -rp "Option: " option
	done
}

show_clients() {
	tail -n +2 /etc/openvpn/server/easy-rsa/pki/index.txt | grep "^V" | cut -d '=' -f 2 | nl -s ') '
}

enter_client_name() {
	echo
	echo "Provide a name for the client:"
	read -rp "Name: " unsanitized_client
	[ -z "$unsanitized_client" ] && abort_and_exit
	set_client_name
	while [[ -z "$client" || -e /etc/openvpn/server/easy-rsa/pki/issued/"$client".crt ]]; do
		if [ -z "$client" ]; then
			echo "Invalid client name. Use one word only, no special characters except '-' and '_'."
		else
			echo "$client: invalid name. Client already exists."
		fi
		read -rp "Name: " unsanitized_client
		[ -z "$unsanitized_client" ] && abort_and_exit
		set_client_name
	done
}

build_client_config() {
	cd /etc/openvpn/server/easy-rsa/ || exit 1
	(
		set -x
		./easyrsa --batch --days=3650 build-client-full "$client" nopass >/dev/null 2>&1
	)
}

print_client_action() {
	echo
	echo "$client $1. Configuration available in: $export_dir$client.ovpn"
}

print_check_clients() {
	echo
	echo "Checking for existing client(s)..."
}

check_clients() {
	num_of_clients=$(tail -n +2 /etc/openvpn/server/easy-rsa/pki/index.txt | grep -c "^V")
	if [[ "$num_of_clients" = 0 ]]; then
		echo
		echo "There are no existing clients!"
		exit 1
	fi
}

print_client_total() {
	if [ "$num_of_clients" = 1 ]; then
		printf '\n%s\n' "Total: 1 client"
	elif [ -n "$num_of_clients" ]; then
		printf '\n%s\n' "Total: $num_of_clients clients"
	fi
}

select_client_to() {
	echo
	echo "Select the client to $1:"
	show_clients
	read -rp "Client: " client_num
	[ -z "$client_num" ] && abort_and_exit
	until [[ "$client_num" =~ ^[0-9]+$ && "$client_num" -le "$num_of_clients" ]]; do
		echo "$client_num: invalid selection."
		read -rp "Client: " client_num
		[ -z "$client_num" ] && abort_and_exit
	done
	client=$(tail -n +2 /etc/openvpn/server/easy-rsa/pki/index.txt | grep "^V" | cut -d '=' -f 2 | sed -n "$client_num"p)
}

confirm_revoke_client() {
	if [ "$assume_yes" != 1 ]; then
		echo
		read -rp "Confirm $client revocation? [y/N]: " revoke
		until [[ "$revoke" =~ ^[yYnN]*$ ]]; do
			echo "$revoke: invalid selection."
			read -rp "Confirm $client revocation? [y/N]: " revoke
		done
	else
		revoke=y
	fi
}

print_revoke_client() {
	echo
	echo "Revoking $client..."
}

remove_client_conf() {
	get_export_dir
	ovpn_file="$export_dir$client.ovpn"
	if [ -f "$ovpn_file" ]; then
		echo "Removing $ovpn_file..."
		rm -f "$ovpn_file"
	fi
}

revoke_client_ovpn() {
	cd /etc/openvpn/server/easy-rsa/ || exit 1
	(
		set -x
		./easyrsa --batch revoke "$client" >/dev/null 2>&1
		./easyrsa --batch --days=3650 gen-crl >/dev/null 2>&1
	)
	rm -f /etc/openvpn/server/crl.pem
	rm -f /etc/openvpn/server/easy-rsa/pki/reqs/"$client".req
	rm -f /etc/openvpn/server/easy-rsa/pki/private/"$client".key
	cp /etc/openvpn/server/easy-rsa/pki/crl.pem /etc/openvpn/server/crl.pem
	# CRL is read with each client connection, when OpenVPN is dropped to nobody
	chown nobody:"$group_name" /etc/openvpn/server/crl.pem
	remove_client_conf
}

print_client_revoked() {
	echo
	echo "$client revoked!"
}

print_client_revocation_aborted() {
	echo
	echo "$client revocation aborted!"
}

confirm_remove_ovpn() {
	if [ "$assume_yes" != 1 ]; then
		echo
		read -rp "Confirm OpenVPN removal? [y/N]: " remove
		until [[ "$remove" =~ ^[yYnN]*$ ]]; do
			echo "$remove: invalid selection."
			read -rp "Confirm OpenVPN removal? [y/N]: " remove
		done
	else
		remove=y
	fi
}

print_remove_ovpn() {
	echo
	echo "Removing OpenVPN, please wait..."
}

disable_ovpn_service() {
	local primary_svc
	local fallback_svc

	primary_svc=$(get_service_name "server")
	fallback_svc=$(get_service_name "server-fallback")
	if is_systemd_running; then
		systemctl disable --now "$primary_svc" 2>/dev/null || true
		systemctl disable --now "$fallback_svc" 2>/dev/null || true
	fi
	rm -f "/etc/systemd/system/${primary_svc}.d/disable-limitnproc.conf" \
		"/etc/systemd/system/${primary_svc}.d/99-openvpn-resilience.conf" \
		"/etc/systemd/system/${fallback_svc}.d/99-openvpn-resilience.conf"
	rmdir "/etc/systemd/system/${primary_svc}.d" 2>/dev/null || true
	rmdir "/etc/systemd/system/${fallback_svc}.d" 2>/dev/null || true
	if is_systemd_running; then
		systemctl daemon-reload >/dev/null 2>&1 || true
	fi
}

remove_sysctl_rules() {
	rm -f /etc/sysctl.d/99-openvpn-forward.conf /etc/sysctl.d/99-openvpn-optimize.conf
	if [ ! -f /usr/bin/wg-quick ] && [ ! -f /usr/sbin/ipsec ] \
		&& [ ! -f /usr/local/sbin/ipsec ]; then
		[ -w /proc/sys/net/ipv4/ip_forward ] && echo 0 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
		[ -w /proc/sys/net/ipv6/conf/all/forwarding ] && echo 0 > /proc/sys/net/ipv6/conf/all/forwarding 2>/dev/null || true
	fi
}

remove_rclocal_rules() {
	ipt_cmd="systemctl restart openvpn-iptables.service"
	if grep -qs "$ipt_cmd" /etc/rc.local; then
		sed --follow-symlinks -i "/^$ipt_cmd/d" /etc/rc.local
	fi
}

print_ovpn_removed() {
	echo
	echo "OpenVPN removed!"
}

print_ovpn_removal_aborted() {
	echo
	echo "OpenVPN removal aborted!"
}

extract_conf_value() {
	local conf_file="$1"
	local key="$2"
	awk -v k="$key" '$1 == k { print $2; exit }' "$conf_file" 2>/dev/null || true
}

extract_conf_dns_lines() {
	local conf_file="$1"
	grep -E '^push "dhcp-option DNS ' "$conf_file" 2>/dev/null || true
}

extract_client_remote_host() {
	local client_file="$1"
	awk '$1 == "remote" { print $2; exit }' "$client_file" 2>/dev/null || true
}

restore_optimize_backup() {
	local backup_dir="$1"
	local had_fallback_before="$2"
	local primary_svc
	local fallback_svc
	local sd_dir="${SYSTEMD_DIR:-/etc/systemd/system}"
	local sc_dir="${SYSCTL_DIR:-/etc/sysctl.d}"
	local primary_dropin
	local fallback_dropin
	local ipt_unit="$sd_dir/openvpn-iptables.service"
	local has_v6=0

	primary_svc=$(get_service_name "server")
	fallback_svc=$(get_service_name "server-fallback")
	primary_dropin="$sd_dir/${primary_svc}.d/99-openvpn-resilience.conf"
	fallback_dropin="$sd_dir/${fallback_svc}.d/99-openvpn-resilience.conf"

	[ -f "$backup_dir/server.conf" ] && cp -f "$backup_dir/server.conf" "$OVPN_CONF"
	[ -f "$backup_dir/client-common.txt" ] && cp -f "$backup_dir/client-common.txt" "$OVPN_CLIENT_COMMON"
	grep -qs "^server-ipv6 " "$OVPN_CONF" 2>/dev/null && has_v6=1

	# Roll back newly added or changed fallback listener, firewalld/SELinux ports, and symlinks
	if [ "$had_fallback_before" = 1 ] && [ -f "$backup_dir/server-fallback.conf" ]; then
		cp -f "$backup_dir/server-fallback.conf" "$OVPN_FALLBACK_CONF"
		if [ -n "${fallback_protocol:-}" ] && [ -n "${fallback_port:-}" ] \
			&& { [ "$fallback_protocol" != "${optimize_prev_fb_proto:-}" ] || [ "$fallback_port" != "${optimize_prev_fb_port:-}" ]; }; then
			if systemctl is-active --quiet firewalld.service 2>/dev/null; then
				firewall-cmd -q --remove-port="$fallback_port"/"$fallback_protocol" 2>/dev/null || true
				firewall-cmd -q --permanent --remove-port="$fallback_port"/"$fallback_protocol" 2>/dev/null || true
				if [ -n "${optimize_prev_fb_proto:-}" ] && [ -n "${optimize_prev_fb_port:-}" ]; then
					firewall-cmd -q --add-port="$optimize_prev_fb_port"/"$optimize_prev_fb_proto" 2>/dev/null || true
					firewall-cmd -q --permanent --add-port="$optimize_prev_fb_port"/"$optimize_prev_fb_proto" 2>/dev/null || true
				fi
			fi
			remove_selinux_port "$fallback_protocol" "$fallback_port"
			if [ -n "${optimize_prev_fb_proto:-}" ] && [ -n "${optimize_prev_fb_port:-}" ]; then
				register_selinux_port "$optimize_prev_fb_proto" "$optimize_prev_fb_port" 2>/dev/null || true
			fi
		fi
	else
		if is_systemd_running; then
			systemctl disable --now "$fallback_svc" >/dev/null 2>&1 || true
		fi
		rm -f "$OVPN_FALLBACK_CONF"
		[ "$os" = "openSUSE" ] && rm -f /etc/openvpn/server-fallback.conf
		if [ -n "${fallback_protocol:-}" ] && [ -n "${fallback_port:-}" ]; then
			if systemctl is-active --quiet firewalld.service 2>/dev/null; then
				remove_firewalld_instance_rules "$fallback_protocol" "$fallback_port" \
					"$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6" "$has_v6"
			fi
			remove_selinux_port "$fallback_protocol" "$fallback_port"
		fi
	fi

	# Restore or remove systemd resilience drop-ins
	if [ -f "$backup_dir/primary-resilience.conf" ]; then
		mkdir -p "$sd_dir/${primary_svc}.d"
		cp -f "$backup_dir/primary-resilience.conf" "$primary_dropin"
	else
		rm -f "$primary_dropin"
		rmdir "$sd_dir/${primary_svc}.d" 2>/dev/null || true
	fi
	if [ -f "$backup_dir/fallback-resilience.conf" ]; then
		mkdir -p "$sd_dir/${fallback_svc}.d"
		cp -f "$backup_dir/fallback-resilience.conf" "$fallback_dropin"
	else
		rm -f "$fallback_dropin"
		rmdir "$sd_dir/${fallback_svc}.d" 2>/dev/null || true
	fi

	# Restore or remove sysctl optimize file
	if [ -f "$backup_dir/99-openvpn-optimize.conf" ]; then
		cp -f "$backup_dir/99-openvpn-optimize.conf" "$sc_dir/99-openvpn-optimize.conf"
		sysctl -e -q -p "$sc_dir/99-openvpn-optimize.conf" 2>/dev/null || true
	else
		rm -f "$sc_dir/99-openvpn-optimize.conf"
	fi

	# Restore iptables systemd unit when present before optimization
	if [ -f "$backup_dir/openvpn-iptables.service" ]; then
		if is_systemd_running; then
			systemctl stop openvpn-iptables.service >/dev/null 2>&1 || true
		fi
		cp -f "$backup_dir/openvpn-iptables.service" "$ipt_unit"
	fi

	sync_opensuse_symlinks

	if is_systemd_running; then
		systemctl daemon-reload >/dev/null 2>&1 || true
		[ -f "$backup_dir/openvpn-iptables.service" ] && systemctl restart openvpn-iptables.service >/dev/null 2>&1 || true
		systemctl restart "$primary_svc" >/dev/null 2>&1 || true
		if [ "$had_fallback_before" = 1 ]; then
			systemctl restart "$fallback_svc" >/dev/null 2>&1 || true
		fi
	fi
}

cleanup_replaced_fallback_rules() {
	local old_proto="$1"
	local old_port="$2"

	[ -n "$old_proto" ] && [ -n "$old_port" ] || return 0
	if [ "$old_proto" = "$fallback_protocol" ] && [ "$old_port" = "$fallback_port" ]; then
		return 0
	fi
	if systemctl is-active --quiet firewalld.service 2>/dev/null; then
		firewall-cmd -q --remove-port="$old_port"/"$old_proto" 2>/dev/null || true
		firewall-cmd -q --permanent --remove-port="$old_port"/"$old_proto" 2>/dev/null || true
	elif ! is_systemd_running; then
		resolve_iptables_bins
		if [ -n "$iptables_path" ]; then
			"$iptables_path" -w 5 -D INPUT -p "$old_proto" --dport "$old_port" -j ACCEPT 2>/dev/null || true
		fi
	fi
	remove_selinux_port "$old_proto" "$old_port"
}

load_existing_optimize_state() {
	local raw_proto
	local existing_subnet=""
	local existing_remote_host=""
	local existing_fb_proto=""
	local existing_fb_port=""
	local req_file

	# Verify required PKI and tls-crypt artifacts exist before mutating server config
	for req_file in ca.crt server.crt server.key tc.key; do
		if [ ! -f "$OVPN_DIR/$req_file" ]; then
			exiterr "Required file '$OVPN_DIR/$req_file' is missing; cannot optimize safely."
		fi
	done

	ip=$(extract_conf_value "$OVPN_CONF" "local")
	port=$(extract_conf_value "$OVPN_CONF" "port")
	raw_proto=$(extract_conf_value "$OVPN_CONF" "proto")
	protocol=$(normalize_protocol "$raw_proto" 2>/dev/null) || exiterr "Unsupported protocol '$raw_proto' in $OVPN_CONF."
	if ! check_ip "$ip"; then
		detect_ip
	fi
	if ! validate_port_number "$port"; then
		exiterr "Could not parse valid port from $OVPN_CONF."
	fi

	existing_subnet=$(extract_conf_value "$OVPN_CONF" "server")
	if check_ip "$existing_subnet"; then
		OVPN_SUBNET_V4="$existing_subnet"
	fi

	optimize_dh_mode=$(extract_conf_value "$OVPN_CONF" "dh")
	[ -z "$optimize_dh_mode" ] && optimize_dh_mode="none"
	if [ "$optimize_dh_mode" != "none" ] && [ ! -f "$OVPN_DIR/$optimize_dh_mode" ] && [ ! -f "$optimize_dh_mode" ]; then
		optimize_dh_mode="none"
	fi

	if grep -qs "^server-ipv6 " "$OVPN_CONF"; then
		detect_ipv6
		[ -z "$ip6" ] && ip6="enabled"
	else
		ip6=""
	fi

	custom_dns_push_lines=$(extract_conf_dns_lines "$OVPN_CONF")
	[ -z "$custom_dns_push_lines" ] && dns=2

	if [ -f "$OVPN_CLIENT_COMMON" ]; then
		existing_remote_host=$(extract_client_remote_host "$OVPN_CLIENT_COMMON")
	fi
	if [ -n "$existing_remote_host" ]; then
		public_ip="$existing_remote_host"
	else
		public_ip=""
		check_nat_ip
	fi

	fallback_protocol=""
	optimize_had_fallback=0
	optimize_prev_fb_proto=""
	optimize_prev_fb_port=""
	if [ -e "$OVPN_FALLBACK_CONF" ]; then
		optimize_had_fallback=1
		existing_fb_proto=$(extract_conf_value "$OVPN_FALLBACK_CONF" "proto")
		existing_fb_proto=$(normalize_protocol "$existing_fb_proto" 2>/dev/null || true)
		existing_fb_port=$(extract_conf_value "$OVPN_FALLBACK_CONF" "port")
		optimize_prev_fb_proto="$existing_fb_proto"
		optimize_prev_fb_port="$existing_fb_port"
	fi

	if [ -n "$fallback_proto" ]; then
		fallback_protocol="$fallback_proto"
		fallback_port=$(get_selected_fallback_port "$fallback_protocol" "$protocol" "$port")
		if ! check_fallback_collision "$protocol" "$port" "$fallback_protocol" "$fallback_port"; then
			exiterr "Fallback listener ($fallback_protocol/$fallback_port) cannot match primary listener ($protocol/$port)."
		fi
		if [ "$fallback_protocol" != "$existing_fb_proto" ] || [ "$fallback_port" != "$existing_fb_port" ]; then
			check_port_available_for "$fallback_protocol" "$fallback_port" "--fallback-port"
		fi
	elif [ "$optimize_had_fallback" = 1 ] && [ -n "$existing_fb_proto" ] && validate_port_number "$existing_fb_port"; then
		fallback_protocol="$existing_fb_proto"
		fallback_port="$existing_fb_port"
	fi
}

restart_and_verify_optimize() {
	local backup_dir="$1"
	local had_fallback_before="$2"
	local primary_svc
	local fallback_svc

	is_systemd_running || return 0
	primary_svc=$(get_service_name "server")
	fallback_svc=$(get_service_name "server-fallback")

	if ! systemctl restart "$primary_svc" >/dev/null 2>&1; then
		echo "Error: Failed to restart $primary_svc. Restoring previous configuration..." >&2
		restore_optimize_backup "$backup_dir" "$had_fallback_before"
		exiterr "Optimization rolled back because $primary_svc failed to restart."
	fi
	sleep 1
	if ! systemctl is-active --quiet "$primary_svc"; then
		echo "Error: $primary_svc is not active after restart. Restoring previous configuration..." >&2
		restore_optimize_backup "$backup_dir" "$had_fallback_before"
		exiterr "Optimization rolled back because $primary_svc failed health verification."
	fi
	if [ -e "$OVPN_FALLBACK_CONF" ]; then
		if ! systemctl enable "$fallback_svc" >/dev/null 2>&1 \
			|| ! systemctl restart "$fallback_svc" >/dev/null 2>&1; then
			echo "Error: Failed to start $fallback_svc. Restoring previous configuration..." >&2
			restore_optimize_backup "$backup_dir" "$had_fallback_before"
			exiterr "Optimization rolled back because $fallback_svc failed to start."
		fi
		sleep 1
		if ! systemctl is-active --quiet "$fallback_svc"; then
			echo "Error: $fallback_svc is not active after restart. Restoring previous configuration..." >&2
			restore_optimize_backup "$backup_dir" "$had_fallback_before"
			exiterr "Optimization rolled back because $fallback_svc failed health verification."
		fi
	fi
}

run_optimize() {
	local backup_ts
	local backup_dir
	local sd_dir="${SYSTEMD_DIR:-/etc/systemd/system}"
	local sc_dir="${SYSCTL_DIR:-/etc/sysctl.d}"
	local primary_svc
	local fallback_svc

	if [ ! -e "$OVPN_CONF" ]; then
		exiterr "OpenVPN is not installed on this server."
	fi

	echo
	echo "Applying high-RTT performance and stability optimizations..."
	load_existing_optimize_state

	backup_ts=$(date +%Y%m%d%H%M%S)
	backup_dir=$(mktemp -d "$OVPN_DIR/.optimize-backup-${backup_ts}.XXXXXX")
	chmod 700 "$backup_dir"
	primary_svc=$(get_service_name "server")
	fallback_svc=$(get_service_name "server-fallback")

	cp -f "$OVPN_CONF" "$backup_dir/server.conf"
	[ -f "$OVPN_CLIENT_COMMON" ] && cp -f "$OVPN_CLIENT_COMMON" "$backup_dir/client-common.txt"
	[ -f "$OVPN_FALLBACK_CONF" ] && cp -f "$OVPN_FALLBACK_CONF" "$backup_dir/server-fallback.conf"
	[ -f "$sc_dir/99-openvpn-optimize.conf" ] && cp -f "$sc_dir/99-openvpn-optimize.conf" "$backup_dir/99-openvpn-optimize.conf"
	[ -f "$sd_dir/openvpn-iptables.service" ] && cp -f "$sd_dir/openvpn-iptables.service" "$backup_dir/openvpn-iptables.service"
	[ -f "$sd_dir/${primary_svc}.d/99-openvpn-resilience.conf" ] && cp -f "$sd_dir/${primary_svc}.d/99-openvpn-resilience.conf" "$backup_dir/primary-resilience.conf"
	[ -f "$sd_dir/${fallback_svc}.d/99-openvpn-resilience.conf" ] && cp -f "$sd_dir/${fallback_svc}.d/99-openvpn-resilience.conf" "$backup_dir/fallback-resilience.conf"

	detect_openvpn_capabilities
	write_server_instance_conf "$OVPN_CONF" "$ip" "$protocol" "$port" \
		"$OVPN_SUBNET_V4" "$OVPN_SUBNET_V6" "ipp.txt" "$optimize_dh_mode"
	if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
		write_server_instance_conf "$OVPN_FALLBACK_CONF" "$ip" "$fallback_protocol" "$fallback_port" \
			"$OVPN_FALLBACK_SUBNET_V4" "$OVPN_FALLBACK_SUBNET_V6" "ipp-fallback.txt" "$optimize_dh_mode"
	fi
	create_client_common
	update_sysctl
	cleanup_replaced_fallback_rules "$optimize_prev_fb_proto" "$optimize_prev_fb_port"
	if ! create_firewall_rules; then
		echo "Error: Failed to apply firewall rules. Restoring previous configuration..." >&2
		restore_optimize_backup "$backup_dir" "$optimize_had_fallback"
		exiterr "Optimization rolled back because firewall update failed."
	fi
	if ! update_selinux; then
		echo "Error: Failed to update SELinux port labels. Restoring previous configuration..." >&2
		restore_optimize_backup "$backup_dir" "$optimize_had_fallback"
		exiterr "Optimization rolled back because SELinux port update failed."
	fi
	setup_systemd_resilience
	sync_opensuse_symlinks

	restart_and_verify_optimize "$backup_dir" "$optimize_had_fallback"

	echo
	echo "Optimization complete!"
	echo "Backup saved in: $backup_dir"
	echo "Primary listener: $(get_protocol_text "$protocol")/$port"
	if [ -n "$fallback_protocol" ] && [ -n "$fallback_port" ]; then
		echo "Fallback listener: $(get_protocol_text "$fallback_protocol")/$fallback_port"
		echo "Re-export existing clients with '--exportclient <name>' to receive the dual-endpoint failover profile."
	else
		echo "Re-export existing clients with '--exportclient <name>' to receive updated reconnect and cipher settings."
	fi
	echo "Run 'sudo bash $0 --diagnose' to verify all tuning parameters."
}

diag_pass() {
	diag_pass_count=$((diag_pass_count + 1))
	echo "[PASS] $1"
}

diag_warn() {
	diag_warn_count=$((diag_warn_count + 1))
	echo "[WARN] $1"
}

diag_fail() {
	diag_fail_count=$((diag_fail_count + 1))
	echo "[FAIL] $1"
}

diagnose_server_conf() {
	local label="$1"
	local conf_file="$2"
	local c_proto
	local c_port

	c_port=$(extract_conf_value "$conf_file" "port")
	c_proto=$(extract_conf_value "$conf_file" "proto")
	c_proto=$(normalize_protocol "$c_proto" 2>/dev/null || echo "$c_proto")

	if grep -Eq '^keepalive 10 45$' "$conf_file"; then
		diag_pass "$label: keepalive tuned to '10 45' (fast 45s dead-peer recovery)"
	else
		diag_warn "$label: keepalive is not '10 45' (slow reconnect on dropped flows)"
	fi
	if grep -Eq '^tls-version-min 1\.2$' "$conf_file"; then
		diag_pass "$label: tls-version-min 1.2 enabled (allows TLS 1.3 1-RTT handshake)"
	else
		diag_warn "$label: tls-version-min 1.2 is missing"
	fi
	if grep -Eq '^(data-ciphers|ncp-ciphers) ' "$conf_file"; then
		diag_pass "$label: modern AEAD cipher negotiation configured"
	else
		diag_warn "$label: legacy single-cipher directive detected (missing data-ciphers)"
	fi
	if [ "$c_proto" = "tcp" ]; then
		if grep -Eq '^tcp-nodelay$' "$conf_file" \
			&& grep -Eq '^tcp-queue-limit 256$' "$conf_file" \
			&& grep -Eq '^txqueuelen 1000$' "$conf_file"; then
			diag_pass "$label: TCP cross-Pacific tuning active (tcp-nodelay, queue-limit 256, txqueuelen 1000)"
		else
			diag_warn "$label: TCP queue/nodelay parameters differ from cross-Pacific baseline"
		fi
	elif [ "$c_proto" = "udp" ]; then
		if grep -Eq '^fast-io$' "$conf_file" \
			&& grep -Eq '^mssfix 1320$' "$conf_file" \
			&& grep -Eq '^replay-window 256 30$' "$conf_file" \
			&& grep -Eq '^txqueuelen 1000$' "$conf_file" \
			&& grep -Eq '^sndbuf 1048576$' "$conf_file" \
			&& grep -Eq '^rcvbuf 1048576$' "$conf_file"; then
			diag_pass "$label: UDP cross-Pacific tuning active (fast-io, mssfix 1320, replay-window 256 30, txqueuelen 1000, 1 MiB socket buffers)"
		else
			diag_warn "$label: UDP mssfix/replay-window/queue/buffer parameters differ from cross-Pacific baseline"
		fi
	fi
	if is_systemd_running; then
		if ! hash ss 2>/dev/null && ! hash netstat 2>/dev/null; then
			diag_warn "$label: neither ss nor netstat available to verify listening socket"
		elif port_is_in_use "$c_proto" "$c_port"; then
			diag_pass "$label: listening on $(get_protocol_text "$c_proto")/$c_port"
		else
			diag_fail "$label: nothing is listening on $(get_protocol_text "$c_proto")/$c_port"
		fi
	fi
}

check_qdisc_output_ok() {
	local qdisc_out="$1"
	local root_qdisc
	local flow_limit_val
	local bad_child

	root_qdisc=$(awk 'NR==1 {print $2}' <<< "$qdisc_out")
	if [ "$root_qdisc" = "fq" ]; then
		flow_limit_val=$(awk 'NR==1 {for (i=1; i<NF; i++) if ($i == "flow_limit") {gsub(/p$/, "", $(i+1)); print $(i+1); exit}}' <<< "$qdisc_out")
		if [[ "$flow_limit_val" =~ ^[0-9]+$ ]] && [ "$flow_limit_val" -lt 1000 ]; then
			echo "fq (flow_limit ${flow_limit_val}p < 1000p)"
			return 1
		fi
		echo "fq"
		return 0
	fi
	if [ "$root_qdisc" = "fq_codel" ]; then
		echo "$root_qdisc"
		return 0
	fi
	# Multi-queue NICs (mq) attach fq/fq_codel to each TX queue child
	if [ "$root_qdisc" = "mq" ]; then
		bad_child=$(awk 'NR>1 && $2 != "fq" && $2 != "fq_codel" {print $2; exit}' <<< "$qdisc_out")
		if [ -n "$(awk 'NR>1 {print $2; exit}' <<< "$qdisc_out")" ] && [ -z "$bad_child" ]; then
			echo "mq+fq"
			return 0
		fi
	fi
	echo "${root_qdisc:-unknown}"
	return 1
}

diagnose_sysctl() {
	local val
	local default_iface
	local qdisc_out
	local qdisc_summary

	val=$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo "")
	if [ "$val" = "1" ]; then
		diag_pass "Kernel: net.ipv4.ip_forward = 1"
	else
		diag_fail "Kernel: net.ipv4.ip_forward is '$val' (expected 1)"
	fi

	val=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo "")
	if [ "$val" = "bbr" ]; then
		diag_pass "Kernel: TCP congestion control = bbr"
	else
		diag_warn "Kernel: TCP congestion control is '${val:-unknown}' (bbr recommended for high RTT/loss)"
	fi

	val=$(sysctl -n net.core.default_qdisc 2>/dev/null || echo "")
	if [ "$val" = "fq" ] || [ "$val" = "fq_codel" ]; then
		diag_pass "Kernel: net.core.default_qdisc = $val"
	else
		diag_warn "Kernel: net.core.default_qdisc is '${val:-unknown}' (fq recommended for BBR pacing)"
	fi

	if hash tc 2>/dev/null && hash ip 2>/dev/null; then
		default_iface=$(ip -4 route show default 2>/dev/null | awk '/default/ {for (i=1; i<=NF; i++) if ($i == "dev") {print $(i+1); exit}}')
		if [ -n "$default_iface" ]; then
			qdisc_out=$(tc qdisc show dev "$default_iface" 2>/dev/null || true)
			if qdisc_summary=$(check_qdisc_output_ok "$qdisc_out"); then
				diag_pass "Egress NIC ($default_iface): active qdisc = $qdisc_summary"
			else
				diag_warn "Egress NIC ($default_iface): active qdisc is '$qdisc_summary' (fq with flow_limit >= 1000 recommended)"
			fi
		fi
	fi

	val=$(sysctl -n net.ipv4.tcp_slow_start_after_idle 2>/dev/null || echo "")
	if [ "$val" = "0" ]; then
		diag_pass "Kernel: tcp_slow_start_after_idle = 0 (preserves cwnd across idle pauses)"
	else
		diag_warn "Kernel: tcp_slow_start_after_idle is '${val:-unknown}' (0 recommended for high RTT)"
	fi

	val=$(sysctl -n net.ipv4.tcp_notsent_lowat 2>/dev/null || echo "")
	if [[ "$val" =~ ^[0-9]+$ ]] && [ "$val" -gt 0 ] && [ "$val" -le 524288 ]; then
		diag_pass "Kernel: tcp_notsent_lowat = $val (limits TCP-over-TCP bufferbloat)"
	else
		diag_warn "Kernel: tcp_notsent_lowat is '${val:-unknown}' (262144 recommended)"
	fi

	val=$(sysctl -n net.ipv4.tcp_mtu_probing 2>/dev/null || echo "")
	if [[ "$val" =~ ^[12]$ ]]; then
		diag_pass "Kernel: tcp_mtu_probing = $val"
	else
		diag_warn "Kernel: tcp_mtu_probing is '${val:-unknown}' (1 recommended)"
	fi

	val=$(sysctl -n net.core.rmem_max 2>/dev/null || echo "")
	if [[ "$val" =~ ^[0-9]+$ ]] && [ "$val" -ge 16777216 ]; then
		diag_pass "Kernel: rmem_max = $val bytes"
	else
		diag_warn "Kernel: rmem_max is '${val:-unknown}' (>= 16777216 recommended for 250ms BDP)"
	fi

	val=$(sysctl -n net.ipv4.tcp_keepalive_time 2>/dev/null || echo "")
	if [[ "$val" =~ ^[0-9]+$ ]] && [ "$val" -le 120 ]; then
		diag_pass "Kernel: tcp_keepalive_time = ${val}s (CGNAT-friendly)"
	else
		diag_warn "Kernel: tcp_keepalive_time is '${val:-unknown}' (60 recommended)"
	fi
}

diagnose_firewall_subnet() {
	local label="$1"
	local subnet_cidr="$2"
	local nat_rules=""
	local mangle_rules=""
	local nat_ok=0
	local mss_ok=0

	if systemctl is-active --quiet firewalld.service 2>/dev/null; then
		nat_rules=$(firewall-cmd --direct --get-rules ipv4 nat POSTROUTING 2>/dev/null || true)
		mangle_rules=$(firewall-cmd --direct --get-rules ipv4 mangle FORWARD 2>/dev/null || true)
	else
		resolve_iptables_bins
		if [ -n "$iptables_path" ]; then
			nat_rules=$("$iptables_path" -w 5 -t nat -S POSTROUTING 2>/dev/null || true)
			mangle_rules=$("$iptables_path" -w 5 -t mangle -S FORWARD 2>/dev/null || true)
		fi
	fi

	if grep -Fq "$subnet_cidr" <<< "$nat_rules" && grep -Fq "MASQUERADE" <<< "$(grep -F "$subnet_cidr" <<< "$nat_rules")"; then
		nat_ok=1
	fi
	if grep -Fq "$subnet_cidr" <<< "$mangle_rules" && grep -Fq "TCPMSS" <<< "$(grep -F "$subnet_cidr" <<< "$mangle_rules")"; then
		mss_ok=1
	fi

	if [ "$nat_ok" = 1 ]; then
		diag_pass "Firewall ($label): IPv4 NAT MASQUERADE rule active for $subnet_cidr"
	else
		diag_fail "Firewall ($label): IPv4 NAT MASQUERADE rule missing for $subnet_cidr"
	fi
	if [ "$mss_ok" = 1 ]; then
		diag_pass "Firewall ($label): kernel TCPMSS clamping rule active for $subnet_cidr"
	else
		diag_warn "Firewall ($label): kernel TCPMSS clamping rule not detected for $subnet_cidr (may cause PPPoE/5G stalls)"
	fi
}

diagnose_firewall_and_pki() {
	local prim_subnet
	local fb_subnet

	prim_subnet=$(extract_conf_value "$OVPN_CONF" "server")
	check_ip "$prim_subnet" || prim_subnet="$OVPN_SUBNET_V4"
	diagnose_firewall_subnet "Primary" "$prim_subnet/24"

	if [ -e "$OVPN_FALLBACK_CONF" ]; then
		fb_subnet=$(extract_conf_value "$OVPN_FALLBACK_CONF" "server")
		check_ip "$fb_subnet" || fb_subnet="$OVPN_FALLBACK_SUBNET_V4"
		diagnose_firewall_subnet "Fallback" "$fb_subnet/24"
	fi

	if [ -f "$OVPN_DIR/server.crt" ] && hash openssl 2>/dev/null; then
		if openssl x509 -in "$OVPN_DIR/server.crt" -checkend 2592000 -noout >/dev/null 2>&1; then
			diag_pass "PKI: server certificate valid (>30 days remaining)"
		elif openssl x509 -in "$OVPN_DIR/server.crt" -checkend 0 -noout >/dev/null 2>&1; then
			diag_warn "PKI: server certificate expires within 30 days"
		else
			diag_fail "PKI: server certificate has expired"
		fi
	else
		diag_fail "PKI: $OVPN_DIR/server.crt missing"
	fi

	if [ -f "$OVPN_DIR/crl.pem" ]; then
		diag_pass "PKI: CRL file present ($OVPN_DIR/crl.pem)"
	else
		diag_fail "PKI: CRL file missing ($OVPN_DIR/crl.pem)"
	fi
}

run_diagnose() {
	local primary_svc
	local fallback_svc

	if [ ! -e "$OVPN_CONF" ]; then
		exiterr "OpenVPN is not installed on this server."
	fi

	diag_pass_count=0
	diag_warn_count=0
	diag_fail_count=0

	echo
	echo "OpenVPN Cross-Pacific Health & Tuning Diagnostics"
	echo "-------------------------------------------------"
	detect_openvpn_capabilities
	echo "Detected OpenVPN version: ${ovpn_major}.${ovpn_minor} (data-ciphers=${ovpn_supports_data_ciphers}, chacha20=${ovpn_supports_chacha20})"
	echo

	if is_systemd_running; then
		primary_svc=$(get_service_name "server")
		if systemctl is-active --quiet "$primary_svc"; then
			diag_pass "Service: $primary_svc is active"
		else
			diag_fail "Service: $primary_svc is NOT active"
		fi
		if [ -e "$OVPN_FALLBACK_CONF" ]; then
			fallback_svc=$(get_service_name "server-fallback")
			if systemctl is-active --quiet "$fallback_svc"; then
				diag_pass "Service: $fallback_svc is active"
			else
				diag_fail "Service: $fallback_svc is NOT active"
			fi
		fi
	else
		echo "[INFO] systemd is not active in this environment; skipping service unit checks."
	fi

	diagnose_server_conf "Primary ($OVPN_CONF)" "$OVPN_CONF"
	if [ -e "$OVPN_FALLBACK_CONF" ]; then
		diagnose_server_conf "Fallback ($OVPN_FALLBACK_CONF)" "$OVPN_FALLBACK_CONF"
	fi

	if [ -f "$OVPN_CLIENT_COMMON" ]; then
		if grep -Eq '^connect-retry ' "$OVPN_CLIENT_COMMON" && grep -Eq '^connect-timeout ' "$OVPN_CLIENT_COMMON"; then
			diag_pass "Client template: tuned connect-retry and connect-timeout present"
		else
			diag_warn "Client template: missing tuned connect-retry/connect-timeout directives"
		fi
		if [ -e "$OVPN_FALLBACK_CONF" ]; then
			if grep -Eq '^<connection>$' "$OVPN_CLIENT_COMMON"; then
				diag_pass "Client template: dual-endpoint <connection> failover configured"
			else
				diag_warn "Client template: fallback server exists but client-common.txt lacks <connection> blocks"
			fi
		fi
	else
		diag_fail "Client template: $OVPN_CLIENT_COMMON missing"
	fi

	diagnose_sysctl
	diagnose_firewall_and_pki

	echo
	echo "Summary: $diag_pass_count passed, $diag_warn_count warnings, $diag_fail_count failed."
	if [ "$diag_warn_count" -gt 0 ] || [ "$diag_fail_count" -gt 0 ]; then
		echo "Tip: Run 'sudo bash $0 --optimize' to apply recommended optimizations."
	fi
	[ "$diag_fail_count" -eq 0 ]
}

ovpnsetup() {

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

check_root
check_shell
check_kernel
check_os
check_os_ver
check_tun

OVPN_DIR="${OVPN_DIR:-/etc/openvpn/server}"
OVPN_CONF="${OVPN_CONF:-$OVPN_DIR/server.conf}"
OVPN_FALLBACK_CONF="${OVPN_FALLBACK_CONF:-$OVPN_DIR/server-fallback.conf}"
OVPN_CLIENT_COMMON="${OVPN_CLIENT_COMMON:-$OVPN_DIR/client-common.txt}"
OVPN_SUBNET_V4="${OVPN_SUBNET_V4:-10.8.0.0}"
OVPN_SUBNET_V6="${OVPN_SUBNET_V6:-fddd:1194:1194:1194::}"
OVPN_FALLBACK_SUBNET_V4="${OVPN_FALLBACK_SUBNET_V4:-10.9.0.0}"
OVPN_FALLBACK_SUBNET_V6="${OVPN_FALLBACK_SUBNET_V6:-fddd:1194:1194:1195::}"
OVPN_TCP_MSS_V4="${OVPN_TCP_MSS_V4:-1260}"
OVPN_TCP_MSS_V6="${OVPN_TCP_MSS_V6:-1220}"

auto=0
assume_yes=0
add_client=0
export_client=0
list_clients=0
revoke_client=0
remove_ovpn=0
optimize_ovpn=0
diagnose_ovpn=0
public_ip=""
listen_addr=""
server_addr=""
server_proto=""
server_port=""
fallback_proto=""
fallback_port=""
fallback_protocol=""
first_client_name=""
unsanitized_client=""
client=""
dns=""
dns1=""
dns2=""
custom_dns_push_lines=""

parse_args "$@"
check_args

if [ "$add_client" = 1 ]; then
	show_header
	echo
	build_client_config
	new_client
	print_client_action added
	exit 0
fi

if [ "$export_client" = 1 ]; then
	show_header
	new_client
	print_client_action exported
	exit 0
fi

if [ "$list_clients" = 1 ]; then
	show_header
	print_check_clients
	check_clients
	echo
	show_clients
	print_client_total
	exit 0
fi

if [ "$revoke_client" = 1 ]; then
	show_header
	confirm_revoke_client
	if [[ "$revoke" =~ ^[yY]$ ]]; then
		print_revoke_client
		revoke_client_ovpn
		print_client_revoked
		exit 0
	else
		print_client_revocation_aborted
		exit 1
	fi
fi

if [ "$optimize_ovpn" = 1 ]; then
	show_header
	run_optimize
	exit 0
fi

if [ "$diagnose_ovpn" = 1 ]; then
	show_header
	run_diagnose
	exit $?
fi

if [ "$remove_ovpn" = 1 ]; then
	show_header
	confirm_remove_ovpn
	if [[ "$remove" =~ ^[yY]$ ]]; then
		print_remove_ovpn
		remove_firewall_rules
		disable_ovpn_service
		remove_sysctl_rules
		remove_rclocal_rules
		remove_pkgs
		print_ovpn_removed
		exit 0
	else
		print_ovpn_removal_aborted
		exit 1
	fi
fi

if [[ ! -e "$OVPN_CONF" ]]; then
	check_nftables
	install_wget
	install_iproute
	show_welcome
	if [ "$auto" = 0 ]; then
		enter_server_address
	else
		if [ -n "$listen_addr" ]; then
			ip="$listen_addr"
		else
			detect_ip
		fi
		if [ -n "$server_addr" ]; then
			public_ip="$server_addr"
		else
			check_nat_ip
		fi
	fi
	show_config
	detect_ipv6
	select_protocol
	select_port
	select_fallback
	if [ "$auto" = 0 ]; then
		select_dns
	fi
	enter_first_client_name
	show_setup_ready
	check_firewall
	confirm_setup
	show_start_setup
	install_pkgs
	install_easyrsa
	create_pki_and_certs
	create_server_config
	update_sysctl
	create_firewall_rules || exiterr "Failed to configure firewall rules."
	if [ "$os" != "openSUSE" ]; then
		update_rclocal
	fi
	update_selinux || exiterr "Failed to configure SELinux port labels."
	create_client_common
	setup_systemd_resilience
	start_openvpn_service
	new_client
	if [ "$auto" != 0 ] && check_dns_name "$server_addr"; then
		show_dns_name_note "$server_addr"
	fi
	finish_setup
else
	show_header
	select_menu_option
	case "$option" in
		1)
			enter_client_name
			build_client_config
			new_client
			print_client_action added
			exit 0
		;;
		2)
			check_clients
			select_client_to export
			new_client
			print_client_action exported
			exit 0
		;;
		3)
			print_check_clients
			check_clients
			echo
			show_clients
			print_client_total
			exit 0
		;;
		4)
			check_clients
			select_client_to revoke
			confirm_revoke_client
			if [[ "$revoke" =~ ^[yY]$ ]]; then
				print_revoke_client
				revoke_client_ovpn
				print_client_revoked
				exit 0
			else
				print_client_revocation_aborted
				exit 1
			fi
		;;
		5)
			confirm_remove_ovpn
			if [[ "$remove" =~ ^[yY]$ ]]; then
				print_remove_ovpn
				remove_firewall_rules
				disable_ovpn_service
				remove_sysctl_rules
				remove_rclocal_rules
				remove_pkgs
				print_ovpn_removed
				exit 0
			else
				print_ovpn_removal_aborted
				exit 1
			fi
		;;
		6)
			run_optimize
			exit 0
		;;
		7)
			run_diagnose
			exit $?
		;;
		8)
			exit 0
		;;
	esac
fi
}

## Defer setup until we have the complete script
if [ "${OVPN_TEST_SOURCE_ONLY:-0}" != "1" ]; then
	ovpnsetup "$@"
	exit 0
fi
