#!/bin/bash
# Unit test suite for openvpn-install.sh helpers and configuration generators.
# Runs offline without root privileges or mutating host state.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TARGET_SCRIPT="$REPO_ROOT/openvpn-install.sh"

TESTS_RUN=0
TESTS_FAILED=0

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

assert_eq() {
	local expected="$1"
	local actual="$2"
	local msg="$3"
	TESTS_RUN=$((TESTS_RUN + 1))
	if [ "$expected" != "$actual" ]; then
		echo "FAIL: $msg (expected='$expected', actual='$actual')" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

assert_rc() {
	local expected_rc="$1"
	local actual_rc="$2"
	local msg="$3"
	TESTS_RUN=$((TESTS_RUN + 1))
	if [ "$expected_rc" -ne "$actual_rc" ]; then
		echo "FAIL: $msg (expected rc=$expected_rc, actual rc=$actual_rc)" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

assert_file_contains() {
	local file="$1"
	local pattern="$2"
	local msg="$3"
	TESTS_RUN=$((TESTS_RUN + 1))
	if ! grep -Eq -- "$pattern" "$file"; then
		echo "FAIL: $msg (pattern '$pattern' not found in $file)" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

assert_file_not_contains() {
	local file="$1"
	local pattern="$2"
	local msg="$3"
	TESTS_RUN=$((TESTS_RUN + 1))
	if grep -Eq -- "$pattern" "$file"; then
		echo "FAIL: $msg (unexpected pattern '$pattern' found in $file)" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

# Global fixture variables are consumed inside sourced functions from openvpn-install.sh.
# shellcheck disable=SC2034
reset_state() {
	OVPN_DIR="$TMP_ROOT/etc-openvpn-$RANDOM"
	SYSTEMD_DIR="$TMP_ROOT/systemd-$RANDOM"
	SYSCTL_DIR="$TMP_ROOT/sysctl-$RANDOM"
	mkdir -p "$OVPN_DIR" "$SYSTEMD_DIR" "$SYSCTL_DIR"
	OVPN_CONF="$OVPN_DIR/server.conf"
	OVPN_FALLBACK_CONF="$OVPN_DIR/server-fallback.conf"
	OVPN_CLIENT_COMMON="$OVPN_DIR/client-common.txt"
	OVPN_SUBNET_V4="10.8.0.0"
	OVPN_SUBNET_V6="fddd:1194:1194:1194::"
	OVPN_FALLBACK_SUBNET_V4="10.9.0.0"
	OVPN_FALLBACK_SUBNET_V6="fddd:1194:1194:1195::"
	OVPN_TCP_MSS_V4="1260"
	OVPN_TCP_MSS_V6="1220"

	os="ubuntu"
	os_version="2404"
	group_name="nogroup"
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
	ip="203.0.113.10"
	ip6=""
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
	dns="2"
	dns1=""
	dns2=""
	custom_dns_push_lines=""
	ovpn_major=2
	ovpn_minor=6
	ovpn_supports_data_ciphers=1
	ovpn_supports_genkey_tlscrypt=1
	ovpn_supports_tls_groups=1
	ovpn_supports_chacha20=1
}

# Source script functions without invoking ovpnsetup
export OVPN_TEST_SOURCE_ONLY=1
# shellcheck source=../openvpn-install.sh
source "$TARGET_SCRIPT"

test_protocol_and_fallback_defaults() {
	assert_eq "tcp" "$(normalize_protocol "TCP")" "normalize uppercase TCP"
	assert_eq "tcp" "$(normalize_protocol "tcp-server")" "normalize tcp-server"
	assert_eq "tcp" "$(normalize_protocol "tcp4")" "normalize tcp4"
	assert_eq "udp" "$(normalize_protocol "udp6")" "normalize udp6"

	local rc=0
	normalize_protocol "sctp" >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "reject invalid protocol"

	assert_eq "1194" "$(get_default_fallback_port udp tcp 443)" "fallback UDP default when primary TCP 443"
	assert_eq "1195" "$(get_default_fallback_port udp udp 1194)" "fallback UDP default avoids primary UDP 1194"
	assert_eq "8443" "$(get_default_fallback_port tcp tcp 443)" "fallback TCP default avoids primary TCP 443"
	assert_eq "443" "$(get_default_fallback_port tcp udp 1194)" "fallback TCP default uses 443 when primary UDP"

	rc=0
	check_fallback_collision tcp 443 tcp 443 || rc=$?
	assert_rc 1 "$rc" "detect primary/fallback collision on same proto and port"

	rc=0
	check_fallback_collision tcp 443 udp 443 || rc=$?
	assert_rc 0 "$rc" "allow same port number across different protocols"

	os="ubuntu"
	assert_eq "openvpn-server@server.service" "$(get_service_name server)" "systemd service name on ubuntu"
	assert_eq "openvpn-server@server-fallback.service" "$(get_service_name server-fallback)" "fallback systemd service name"
	# shellcheck disable=SC2034
	os="openSUSE"
	assert_eq "openvpn@server-fallback.service" "$(get_service_name server-fallback)" "fallback service name on openSUSE"
}

test_cli_parsing_and_validation() {
	reset_state
	parse_args --auto --proto tcp --port 443 --fallback-proto udp --fallback-port 1194
	check_args
	assert_eq "1" "$auto" "auto flag set"
	assert_eq "tcp" "$server_proto" "primary proto parsed"
	assert_eq "443" "$server_port" "primary port parsed"
	assert_eq "udp" "$fallback_proto" "fallback proto parsed"
	assert_eq "1194" "$fallback_port" "fallback port parsed"

	# Fallback port without fallback proto must fail
	reset_state
	local rc=0
	(parse_args --auto --fallback-port 8443 && check_args) >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "reject --fallback-port without --fallback-proto"

	# Fallback colliding with primary must fail
	reset_state
	rc=0
	(parse_args --auto --proto tcp --port 443 --fallback-proto tcp --fallback-port 443 && check_args) >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "reject identical primary and fallback proto/port"

	# --optimize and --diagnose require installed server.conf
	reset_state
	rc=0
	(parse_args --optimize && check_args) >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "reject --optimize when OpenVPN not installed"

	reset_state
	rc=0
	(parse_args --diagnose && check_args) >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "reject --diagnose when OpenVPN not installed"

	# --optimize with --fallback-proto allowed when server.conf exists
	reset_state
	touch "$OVPN_CONF"
	rc=0
	(parse_args --optimize --fallback-proto udp --fallback-port 1194 && check_args) >/dev/null 2>&1 || rc=$?
	assert_rc 0 "$rc" "allow --optimize with --fallback-proto on installed server"

	# --optimize and --diagnose together must fail
	reset_state
	touch "$OVPN_CONF"
	rc=0
	(parse_args --optimize --diagnose && check_args) >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "reject --optimize combined with --diagnose"
}

test_ram_tiered_sysctl_generation() {
	reset_state
	assert_eq "16777216" "$(OVPN_MEM_TOTAL_KB=524288 get_sysctl_buffer_max)" "512 MiB VPS caps socket buffer at 16 MiB"
	assert_eq "33554432" "$(OVPN_MEM_TOTAL_KB=2097152 get_sysctl_buffer_max)" "2 GiB VPS caps socket buffer at 32 MiB"

	local sysctl_out="$TMP_ROOT/sysctl-opt.conf"
	OVPN_MEM_TOTAL_KB=2097152 write_sysctl_optimize_conf "$sysctl_out" "1" "fq"
	assert_file_contains "$sysctl_out" '^net\.core\.rmem_max = 33554432$' "32 MiB rmem_max written"
	assert_file_contains "$sysctl_out" '^net\.ipv4\.tcp_slow_start_after_idle = 0$' "slow_start_after_idle disabled"
	assert_file_contains "$sysctl_out" '^net\.ipv4\.tcp_notsent_lowat = 262144$' "tcp_notsent_lowat configured"
	assert_file_contains "$sysctl_out" '^net\.ipv4\.tcp_mtu_probing = 1$' "tcp_mtu_probing enabled"
	assert_file_contains "$sysctl_out" '^net\.ipv4\.tcp_keepalive_time = 60$' "tcp_keepalive_time tuned for CGNAT"
	assert_file_contains "$sysctl_out" '^net\.core\.default_qdisc = fq$' "fq qdisc written when bbr enabled"
	assert_file_contains "$sysctl_out" '^net\.ipv4\.tcp_congestion_control = bbr$' "bbr written when available"

	local sysctl_nobbr="$TMP_ROOT/sysctl-nobbr.conf"
	OVPN_MEM_TOTAL_KB=524288 write_sysctl_optimize_conf "$sysctl_nobbr" "0" "fq_codel"
	assert_file_contains "$sysctl_nobbr" '^net\.core\.rmem_max = 16777216$' "16 MiB rmem_max for low-RAM VPS"
	assert_file_not_contains "$sysctl_nobbr" '^net\.ipv4\.tcp_congestion_control = bbr$' "no bbr when unavailable"
}

test_server_config_rendering_versions_and_protocols() {
	reset_state
	# OpenVPN 2.6 TCP with ChaCha20
	write_server_instance_conf "$OVPN_CONF" "203.0.113.10" "tcp" "443" "10.8.0.0" "fddd:1194:1194:1194::" "ipp.txt" "none"
	assert_file_contains "$OVPN_CONF" '^proto tcp$' "TCP server proto"
	assert_file_contains "$OVPN_CONF" '^port 443$' "TCP server port 443"
	assert_file_contains "$OVPN_CONF" '^dh none$' "ECDH dh none"
	assert_file_contains "$OVPN_CONF" '^tls-groups X25519:prime256v1$' "OpenVPN 2.6 tls-groups X25519:prime256v1"
	assert_file_contains "$OVPN_CONF" '^tls-version-min 1\.2$' "TLS min 1.2"
	assert_file_contains "$OVPN_CONF" '^keepalive 10 45$' "45s dead-peer recovery keepalive"
	assert_file_contains "$OVPN_CONF" '^data-ciphers AES-128-GCM:CHACHA20-POLY1305:AES-256-GCM$' "OpenVPN 2.6 data-ciphers with ChaCha20"
	assert_file_contains "$OVPN_CONF" '^tcp-nodelay$' "TCP nodelay"
	assert_file_contains "$OVPN_CONF" '^tcp-queue-limit 256$' "TCP queue limit 256"
	assert_file_contains "$OVPN_CONF" '^txqueuelen 1000$' "TCP txqueuelen 1000"
	assert_file_not_contains "$OVPN_CONF" '^fast-io$' "no fast-io on TCP"
	assert_file_not_contains "$OVPN_CONF" '^mssfix ' "no mssfix on TCP"

	# OpenVPN 2.6 UDP fallback instance
	write_server_instance_conf "$OVPN_FALLBACK_CONF" "203.0.113.10" "udp" "1194" "10.9.0.0" "fddd:1194:1194:1195::" "ipp-fallback.txt" "none"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^proto udp$' "UDP fallback proto"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^server 10\.9\.0\.0 255\.255\.255\.0$' "UDP fallback uses 10.9.0.0/24"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^ifconfig-pool-persist ipp-fallback\.txt$' "UDP fallback separate ipp file"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^fast-io$' "UDP fast-io"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^mssfix 1320$' "UDP mssfix 1320"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^replay-window 256 30$' "UDP replay-window 256 30"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^txqueuelen 1000$' "UDP txqueuelen 1000"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^sndbuf 1048576$' "UDP 1 MiB sndbuf"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^rcvbuf 1048576$' "UDP 1 MiB rcvbuf"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^mute-replay-warnings$' "UDP mute-replay-warnings"
	assert_file_contains "$OVPN_FALLBACK_CONF" '^explicit-exit-notify 1$' "UDP explicit-exit-notify 1"

	# OpenVPN 2.4 compatibility downgrade
	reset_state
	# shellcheck disable=SC2034
	ovpn_major=2
	# shellcheck disable=SC2034
	ovpn_minor=4
	# shellcheck disable=SC2034
	ovpn_supports_data_ciphers=0
	# shellcheck disable=SC2034
	ovpn_supports_tls_groups=0
	# shellcheck disable=SC2034
	ovpn_supports_chacha20=0
	write_server_instance_conf "$OVPN_CONF" "203.0.113.10" "tcp" "443" "10.8.0.0" "fddd:1194:1194:1194::" "ipp.txt" "dh.pem"
	assert_file_contains "$OVPN_CONF" '^dh dh\.pem$' "preserve dh.pem when requested"
	assert_file_contains "$OVPN_CONF" '^ecdh-curve prime256v1$' "OpenVPN 2.4 uses ecdh-curve prime256v1"
	assert_file_contains "$OVPN_CONF" '^ncp-ciphers AES-128-GCM:AES-256-GCM$' "OpenVPN 2.4 ncp-ciphers"
	assert_file_contains "$OVPN_CONF" '^cipher AES-128-GCM$' "OpenVPN 2.4 cipher fallback"
	assert_file_not_contains "$OVPN_CONF" '^data-ciphers ' "no data-ciphers on OpenVPN 2.4"
}

test_client_common_single_and_failover() {
	reset_state
	write_client_common "$OVPN_CLIENT_COMMON" "vpn.example.com" "tcp" "443" "" ""
	assert_file_contains "$OVPN_CLIENT_COMMON" '^proto tcp$' "single-endpoint top-level proto"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^remote vpn\.example\.com 443$' "single-endpoint top-level remote"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^connect-retry 2 15$' "single-endpoint connect-retry"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^connect-timeout 15$' "single-endpoint connect-timeout"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^tls-version-min 1\.2$' "client TLS min 1.2"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^ignore-unknown-option .*data-ciphers' "client ignore-unknown-option includes data-ciphers"
	assert_file_not_contains "$OVPN_CLIENT_COMMON" '^<connection>$' "single-endpoint omits connection blocks"

	# Failover dual-protocol template
	write_client_common "$OVPN_CLIENT_COMMON" "vpn.example.com" "tcp" "443" "udp" "1194"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^<connection>$' "failover emits connection blocks"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^remote vpn\.example\.com 443$' "failover primary remote"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^remote vpn\.example\.com 1194$' "failover secondary remote"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^proto tcp$' "failover primary tcp"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^proto udp$' "failover secondary udp"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^mssfix 1320$' "failover UDP block includes client mssfix 1320"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^explicit-exit-notify 1$' "failover UDP block includes explicit-exit-notify 1"
	assert_file_not_contains "$OVPN_CLIENT_COMMON" '^(sndbuf|rcvbuf) ' "mixed TCP+UDP failover omits global sndbuf/rcvbuf"
	assert_eq "vpn.example.com" "$(extract_client_remote_host "$OVPN_CLIENT_COMMON")" "extract_client_remote_host works with <connection> blocks"

	# Single-endpoint UDP client includes mssfix and 512 KiB UDP socket buffers
	write_client_common "$OVPN_CLIENT_COMMON" "vpn.example.com" "udp" "1194" "" ""
	assert_file_contains "$OVPN_CLIENT_COMMON" '^mssfix 1320$' "single UDP client mssfix 1320"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^sndbuf 524288$' "single UDP client 512 KiB sndbuf"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^rcvbuf 524288$' "single UDP client 512 KiB rcvbuf"
	assert_file_contains "$OVPN_CLIENT_COMMON" '^explicit-exit-notify 1$' "single UDP client explicit-exit-notify 1"

	# Re-render failover to verify no global proto/remote precedes <connection>
	write_client_common "$OVPN_CLIENT_COMMON" "vpn.example.com" "tcp" "443" "udp" "1194"

	# Ensure proto/remote do NOT appear before first <connection>
	local before_conn
	before_conn=$(sed '/^<connection>$/,$d' "$OVPN_CLIENT_COMMON")
	TESTS_RUN=$((TESTS_RUN + 1))
	if printf '%s\n' "$before_conn" | grep -Eq '^(proto|remote) '; then
		echo "FAIL: global proto/remote must not precede <connection> blocks" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

test_legacy_config_extraction_for_optimize() {
	reset_state
	cat > "$OVPN_CONF" <<'EOF'
local 10.0.0.5
port 443
proto tcp
dev tun
ca ca.crt
cert server.crt
key server.key
dh dh.pem
auth SHA256
tls-crypt tc.key
topology subnet
server 10.8.0.0 255.255.255.0
push "redirect-gateway def1 ipv6 bypass-dhcp"
ifconfig-pool-persist ipp.txt
push "dhcp-option DNS 1.1.1.1"
push "dhcp-option DNS 1.0.0.1"
push "block-outside-dns"
keepalive 10 120
cipher AES-128-GCM
user nobody
group nogroup
persist-key
persist-tun
verb 3
crl-verify crl.pem
EOF
	cat > "$OVPN_CLIENT_COMMON" <<'EOF'
client
dev tun
proto tcp
remote east.example.com 443
resolv-retry infinite
nobind
EOF

	assert_eq "10.0.0.5" "$(extract_conf_value "$OVPN_CONF" "local")" "extract local IP"
	assert_eq "443" "$(extract_conf_value "$OVPN_CONF" "port")" "extract port"
	assert_eq "tcp" "$(extract_conf_value "$OVPN_CONF" "proto")" "extract proto"
	assert_eq "dh.pem" "$(extract_conf_value "$OVPN_CONF" "dh")" "extract dh mode"
	assert_eq "east.example.com" "$(extract_client_remote_host "$OVPN_CLIENT_COMMON")" "extract remote host"

	local dns_lines
	dns_lines=$(extract_conf_dns_lines "$OVPN_CONF")
	TESTS_RUN=$((TESTS_RUN + 1))
	if ! printf '%s\n' "$dns_lines" | grep -q 'push "dhcp-option DNS 1\.1\.1\.1"' \
		|| ! printf '%s\n' "$dns_lines" | grep -q 'push "dhcp-option DNS 1\.0\.0\.1"'; then
		echo "FAIL: extract_conf_dns_lines did not preserve custom DNS entries" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

test_optimize_backup_rollback() {
	reset_state
	local backup_dir="$TMP_ROOT/backup-test"
	local primary_dropin="$SYSTEMD_DIR/openvpn-server@server.service.d/99-openvpn-resilience.conf"
	local fallback_dropin="$SYSTEMD_DIR/openvpn-server@server-fallback.service.d/99-openvpn-resilience.conf"
	mkdir -p "$backup_dir" \
		"$SYSTEMD_DIR/openvpn-server@server.service.d" \
		"$SYSTEMD_DIR/openvpn-server@server-fallback.service.d"

	echo "ORIGINAL_SERVER" > "$backup_dir/server.conf"
	echo "ORIGINAL_CLIENT" > "$backup_dir/client-common.txt"
	echo "ORIGINAL_IPTABLES_UNIT" > "$backup_dir/openvpn-iptables.service"
	echo "BROKEN_SERVER" > "$OVPN_CONF"
	echo "BROKEN_CLIENT" > "$OVPN_CLIENT_COMMON"
	echo "NEW_FALLBACK" > "$OVPN_FALLBACK_CONF"
	echo "NEW_SYSCTL" > "$SYSCTL_DIR/99-openvpn-optimize.conf"
	echo "BROKEN_IPTABLES_UNIT" > "$SYSTEMD_DIR/openvpn-iptables.service"
	echo "NEW_DROPIN" > "$primary_dropin"
	echo "NEW_FB_DROPIN" > "$fallback_dropin"

	restore_optimize_backup "$backup_dir" "0"
	assert_eq "ORIGINAL_SERVER" "$(cat "$OVPN_CONF")" "rollback restores server.conf"
	assert_eq "ORIGINAL_CLIENT" "$(cat "$OVPN_CLIENT_COMMON")" "rollback restores client-common.txt"
	assert_eq "ORIGINAL_IPTABLES_UNIT" "$(cat "$SYSTEMD_DIR/openvpn-iptables.service")" "rollback restores openvpn-iptables.service"
	TESTS_RUN=$((TESTS_RUN + 1))
	if [ -e "$OVPN_FALLBACK_CONF" ]; then
		echo "FAIL: rollback must remove newly created fallback config when had_fallback=0" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
	TESTS_RUN=$((TESTS_RUN + 1))
	if [ -e "$SYSCTL_DIR/99-openvpn-optimize.conf" ]; then
		echo "FAIL: rollback must remove newly created 99-openvpn-optimize.conf when absent before optimize" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
	TESTS_RUN=$((TESTS_RUN + 1))
	if [ -e "$primary_dropin" ] || [ -e "$fallback_dropin" ]; then
		echo "FAIL: rollback must remove newly created resilience drop-ins" >&2
		TESTS_FAILED=$((TESTS_FAILED + 1))
	fi
}

test_qdisc_and_port_and_iptables_helpers() {
	reset_state
	local rc=0
	port_is_in_use tcp "" || rc=$?
	assert_rc 1 "$rc" "port_is_in_use rejects empty port"

	rc=0
	port_is_in_use tcp "notaport" || rc=$?
	assert_rc 1 "$rc" "port_is_in_use rejects non-numeric port"

	local qdisc_mq_fq
	qdisc_mq_fq=$'qdisc mq 0: root\nqdisc fq 0: parent :1 limit 10000p\nqdisc fq 0: parent :2 limit 10000p'
	assert_eq "mq+fq" "$(check_qdisc_output_ok "$qdisc_mq_fq")" "detect multi-queue mq with child fq"

	local qdisc_mq_pfifo
	qdisc_mq_pfifo=$'qdisc mq 0: root\nqdisc pfifo_fast 0: parent :1'
	rc=0
	check_qdisc_output_ok "$qdisc_mq_pfifo" >/dev/null || rc=$?
	assert_rc 1 "$rc" "flag mq with pfifo_fast children as non-fq"

	assert_eq "fq" "$(check_qdisc_output_ok 'qdisc fq 0: root refcnt 2')" "detect direct fq root qdisc"
	assert_eq "fq" "$(check_qdisc_output_ok 'qdisc fq 8001: root refcnt 2 limit 10000p flow_limit 2000p buckets 1024')" "accept fq root qdisc with flow_limit 2000p"

	rc=0
	check_qdisc_output_ok 'qdisc fq 8001: root refcnt 2 limit 10000p flow_limit 100p buckets 1024' >/dev/null || rc=$?
	assert_rc 1 "$rc" "flag fq root qdisc with default flow_limit 100p"

	# Verify append_iptables_instance_unit_rules emits bounded tcpmss set-mss rules
	local unit_file="$TMP_ROOT/test-iptables.service"
	: > "$unit_file"
	# shellcheck disable=SC2034
	iptables_path="/usr/sbin/iptables"
	# shellcheck disable=SC2034
	ip6tables_path="/usr/sbin/ip6tables"
	# shellcheck disable=SC2034
	ip6="2001:db8::1"
	append_iptables_instance_unit_rules "$unit_file" "tcp" "443" "10.8.0.0" "fddd:1194:1194:1194::" "set-mss" "clamp"
	assert_file_contains "$unit_file" '-m tcpmss --mss 1261:65535 -j TCPMSS --set-mss 1260' "iptables unit emits bounded IPv4 TCPMSS set-mss 1260"
	assert_file_contains "$unit_file" 'ip6tables.*-j TCPMSS --clamp-mss-to-pmtu' "iptables unit emits IPv6 clamp fallback"

	# Verify load_existing_optimize_state rejects missing PKI files and preserves custom subnet
	reset_state
	cat > "$OVPN_CONF" <<'EOF'
local 198.51.100.10
port 443
proto tcp
dh none
server 10.77.0.0 255.255.255.0
EOF
	rc=0
	(load_existing_optimize_state) >/dev/null 2>&1 || rc=$?
	assert_rc 1 "$rc" "load_existing_optimize_state refuses to optimize when PKI/tc.key files are missing"

	touch "$OVPN_DIR/ca.crt" "$OVPN_DIR/server.crt" "$OVPN_DIR/server.key" "$OVPN_DIR/tc.key"
	echo "remote vpn.custom.example 443" > "$OVPN_CLIENT_COMMON"
	load_existing_optimize_state
	assert_eq "10.77.0.0" "$OVPN_SUBNET_V4" "load_existing_optimize_state preserves custom IPv4 subnet"
	assert_eq "vpn.custom.example" "$public_ip" "load_existing_optimize_state preserves client remote host"
}

test_protocol_and_fallback_defaults
test_cli_parsing_and_validation
test_ram_tiered_sysctl_generation
test_server_config_rendering_versions_and_protocols
test_client_common_single_and_failover
test_legacy_config_extraction_for_optimize
test_optimize_backup_rollback
test_qdisc_and_port_and_iptables_helpers

echo "Unit tests completed: $TESTS_RUN assertions, $TESTS_FAILED failed."
if [ "$TESTS_FAILED" -ne 0 ]; then
	exit 1
fi
exit 0
