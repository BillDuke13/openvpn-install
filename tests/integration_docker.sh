#!/bin/bash
# End-to-end Linux container integration test suite for openvpn-install.sh.
# Usage: bash tests/integration_docker.sh [docker-image]
# Example: bash tests/integration_docker.sh ubuntu:24.04

set -euo pipefail

IMAGE="${1:-ubuntu:24.04}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "Running Docker integration suite on image: $IMAGE"

docker run --rm -i \
	--cap-add=NET_ADMIN \
	--device=/dev/net/tun \
	-v "$REPO_ROOT/openvpn-install.sh:/opt/src/openvpn-install.sh:ro" \
	"$IMAGE" bash -s <<'EOF'
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
apt-get -yqq update >/dev/null
apt-get -yqq install wget curl kmod procps net-tools iproute2 iptables openssl >/dev/null

mkdir -p /opt/work
cd /opt/work
cp -f /opt/src/openvpn-install.sh ./openvpn.sh
chmod +x ./openvpn.sh

echo "=== [1/4] Testing default --auto install (TCP 443) ==="
bash ./openvpn.sh --auto

grep -q '^proto tcp$' /etc/openvpn/server/server.conf
grep -q '^port 443$' /etc/openvpn/server/server.conf
grep -q '^dh none$' /etc/openvpn/server/server.conf
grep -Eq '^(tls-groups X25519:prime256v1|ecdh-curve prime256v1)$' /etc/openvpn/server/server.conf
grep -q '^tls-version-min 1\.2$' /etc/openvpn/server/server.conf
grep -q '^keepalive 10 45$' /etc/openvpn/server/server.conf
grep -q '^data-ciphers AES-128-GCM:CHACHA20-POLY1305:AES-256-GCM$' /etc/openvpn/server/server.conf
grep -q '^tcp-nodelay$' /etc/openvpn/server/server.conf
grep -q '^tcp-queue-limit 256$' /etc/openvpn/server/server.conf
grep -q '^txqueuelen 1000$' /etc/openvpn/server/server.conf
! grep -q '^fast-io$' /etc/openvpn/server/server.conf
! grep -q '^mssfix ' /etc/openvpn/server/server.conf
test ! -e /etc/openvpn/server/dh.pem

# Verify ECDSA prime256v1 certificate
openssl x509 -in /etc/openvpn/server/server.crt -text -noout | grep -q 'id-ecPublicKey'
openssl x509 -in /etc/openvpn/server/server.crt -text -noout | grep -q 'prime256v1'

# Verify client template and generated .ovpn
grep -q '^proto tcp$' /etc/openvpn/server/client-common.txt
grep -Eq '^remote [^ ]+ 443$' /etc/openvpn/server/client-common.txt
grep -q '^connect-retry 2 15$' /etc/openvpn/server/client-common.txt
grep -q '^connect-timeout 15$' /etc/openvpn/server/client-common.txt
grep -Eq '^remote [^ ]+ 443$' ~/client.ovpn
! grep -q '^<connection>$' ~/client.ovpn

# Verify self-contained sysctl and systemd resilience drop-in
grep -q '^net\.ipv4\.tcp_slow_start_after_idle = 0$' /etc/sysctl.d/99-openvpn-optimize.conf
grep -q '^net\.ipv4\.tcp_notsent_lowat = 262144$' /etc/sysctl.d/99-openvpn-optimize.conf
grep -q '^Restart=on-failure$' /etc/systemd/system/openvpn-server@server.service.d/99-openvpn-resilience.conf
grep -q '^LimitNOFILE=65536$' /etc/systemd/system/openvpn-server@server.service.d/99-openvpn-resilience.conf

# Verify live iptables NAT and TCPMSS rules
iptables -t nat -S POSTROUTING | grep -q '10\.8\.0\.0/24.*MASQUERADE'
if iptables -t mangle -S FORWARD >/dev/null 2>&1; then
	iptables -t mangle -S FORWARD | grep -q 'TCPMSS'
fi

stop_pid() {
	local pid="$1"
	kill "$pid" 2>/dev/null || true
	for _ in 1 2 3 4 5; do
		if ! kill -0 "$pid" 2>/dev/null; then
			return 0
		fi
		sleep 1
	done
	echo "Note: PID $pid still alive after SIGTERM; sending SIGKILL" >&2
	ps -p "$pid" -o pid,stat,args >&2 || true
	kill -9 "$pid" 2>/dev/null || true
	sleep 1
}

# Start real OpenVPN daemon to prove config, certs, tls-crypt and TUN initialize cleanly
openvpn --cd /etc/openvpn/server --config /etc/openvpn/server/server.conf --daemon --writepid /run/ovpn-test-primary.pid
sleep 2
test -s /run/ovpn-test-primary.pid
kill -0 "$(cat /run/ovpn-test-primary.pid)"
ss -H -ltn | grep -q ':443 '
stop_pid "$(cat /run/ovpn-test-primary.pid)"
rm -f /run/ovpn-test-primary.pid

# Verify --diagnose succeeds
bash ./openvpn.sh --diagnose

echo "=== [2/4] Testing --uninstall and dual-protocol failover (--fallback-proto udp) ==="
bash ./openvpn.sh --uninstall -y
test ! -e /etc/openvpn/server/server.conf
test ! -e /etc/sysctl.d/99-openvpn-optimize.conf
test ! -e /etc/systemd/system/openvpn-iptables.service
! iptables -t nat -S POSTROUTING | grep -q '10\.8\.0\.0/24'
rm -f ~/client.ovpn

bash ./openvpn.sh --auto --fallback-proto udp --clientname alice

grep -q '^proto tcp$' /etc/openvpn/server/server.conf
grep -q '^port 443$' /etc/openvpn/server/server.conf
grep -q '^proto udp$' /etc/openvpn/server/server-fallback.conf
grep -q '^port 1194$' /etc/openvpn/server/server-fallback.conf
grep -q '^server 10\.9\.0\.0 255\.255\.255\.0$' /etc/openvpn/server/server-fallback.conf
grep -q '^mssfix 1320$' /etc/openvpn/server/server-fallback.conf
grep -q '^replay-window 256 30$' /etc/openvpn/server/server-fallback.conf
grep -q '^sndbuf 1048576$' /etc/openvpn/server/server-fallback.conf
grep -q '^rcvbuf 1048576$' /etc/openvpn/server/server-fallback.conf
grep -q '^explicit-exit-notify 1$' /etc/openvpn/server/server-fallback.conf
grep -q '^<connection>$' ~/alice.ovpn
grep -q '^mssfix 1320$' ~/alice.ovpn
grep -Eq '^remote [^ ]+ 443$' ~/alice.ovpn
grep -Eq '^remote [^ ]+ 1194$' ~/alice.ovpn
iptables -t nat -S POSTROUTING | grep -q '10\.9\.0\.0/24.*MASQUERADE'

# Verify BOTH real OpenVPN daemons run simultaneously on TCP 443 and UDP 1194
openvpn --cd /etc/openvpn/server --config /etc/openvpn/server/server.conf --daemon --writepid /run/ovpn-test-primary.pid
openvpn --cd /etc/openvpn/server --config /etc/openvpn/server/server-fallback.conf --daemon --writepid /run/ovpn-test-fallback.pid
sleep 2
kill -0 "$(cat /run/ovpn-test-primary.pid)"
kill -0 "$(cat /run/ovpn-test-fallback.pid)"
ss -H -ltn | grep -q ':443 '
ss -H -lun | grep -q ':1194 '
stop_pid "$(cat /run/ovpn-test-primary.pid)"
stop_pid "$(cat /run/ovpn-test-fallback.pid)"
rm -f /run/ovpn-test-primary.pid /run/ovpn-test-fallback.pid

# Verify client management lifecycle with shared PKI/CRL
bash ./openvpn.sh --addclient bob
test -f ~/bob.ovpn
grep -q '^<connection>$' ~/bob.ovpn
bash ./openvpn.sh --listclients | grep -qi '2 clients'
rm -f ~/bob.ovpn
bash ./openvpn.sh --exportclient bob
test -f ~/bob.ovpn
bash ./openvpn.sh --revokeclient bob -y
test ! -f ~/bob.ovpn
bash ./openvpn.sh --listclients | grep -qi '1 client'
bash ./openvpn.sh --diagnose

echo "=== [3/4] Testing in-place --optimize from legacy single-instance config ==="
rm -f /etc/openvpn/server/server-fallback.conf
cat > /etc/openvpn/server/server.conf <<'LEGACY'
local 127.0.0.1
port 443
proto tcp
dev tun
ca ca.crt
cert server.crt
key server.key
dh none
auth SHA256
tls-crypt tc.key
topology subnet
server 10.8.0.0 255.255.255.0
push "block-ipv6"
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
tcp-nodelay
tcp-queue-limit 256
txqueuelen 1000
LEGACY

cat > /etc/openvpn/server/client-common.txt <<'LEGACY_CLIENT'
client
dev tun
proto tcp
remote east.example.com 443
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
auth SHA256
cipher AES-128-GCM
verb 3
LEGACY_CLIENT

bash ./openvpn.sh --optimize --fallback-proto udp

ls -d /etc/openvpn/server/.optimize-backup-* >/dev/null
grep -q '^keepalive 10 45$' /etc/openvpn/server/server.conf
grep -q '^tcp-queue-limit 256$' /etc/openvpn/server/server.conf
grep -q '^txqueuelen 1000$' /etc/openvpn/server/server.conf
grep -q '^push "dhcp-option DNS 1\.1\.1\.1"$' /etc/openvpn/server/server.conf
grep -q '^push "dhcp-option DNS 1\.0\.0\.1"$' /etc/openvpn/server/server.conf
grep -q '^proto udp$' /etc/openvpn/server/server-fallback.conf
grep -q '^txqueuelen 1000$' /etc/openvpn/server/server-fallback.conf
grep -q '^push "dhcp-option DNS 1\.1\.1\.1"$' /etc/openvpn/server/server-fallback.conf
grep -q '^<connection>$' /etc/openvpn/server/client-common.txt
grep -q '^remote east\.example\.com 443$' /etc/openvpn/server/client-common.txt
grep -q '^remote east\.example\.com 1194$' /etc/openvpn/server/client-common.txt

bash ./openvpn.sh --exportclient alice
grep -q '^remote east\.example\.com 443$' ~/alice.ovpn
grep -q '^remote east\.example\.com 1194$' ~/alice.ovpn
bash ./openvpn.sh --diagnose

# Verify upgraded primary + fallback configs actually boot real OpenVPN daemons
openvpn --cd /etc/openvpn/server --config /etc/openvpn/server/server.conf --daemon --writepid /run/ovpn-test-primary.pid
openvpn --cd /etc/openvpn/server --config /etc/openvpn/server/server-fallback.conf --daemon --writepid /run/ovpn-test-fallback.pid
sleep 2
kill -0 "$(cat /run/ovpn-test-primary.pid)"
kill -0 "$(cat /run/ovpn-test-fallback.pid)"
ss -ltn | tail -n +2 | grep -q ':443 '
ss -lun | tail -n +2 | grep -q ':1194 '
stop_pid "$(cat /run/ovpn-test-primary.pid)"
stop_pid "$(cat /run/ovpn-test-fallback.pid)"
rm -f /run/ovpn-test-primary.pid /run/ovpn-test-fallback.pid

# Switch fallback from UDP 1194 to TCP 8443 and verify old UDP/1194 INPUT rule is cleaned up
bash ./openvpn.sh --optimize --fallback-proto tcp --fallback-port 8443
grep -q '^proto tcp$' /etc/openvpn/server/server-fallback.conf
grep -q '^port 8443$' /etc/openvpn/server/server-fallback.conf
iptables -S INPUT | grep -q -- '--dport 8443'
! iptables -S INPUT | grep -q -- '-p udp .*--dport 1194'
bash ./openvpn.sh --diagnose

echo "=== [4/4] Final cleanup uninstall verification ==="
bash ./openvpn.sh --uninstall -y
test ! -e /etc/openvpn/server/server.conf
test ! -e /etc/openvpn/server/server-fallback.conf
test ! -e /etc/systemd/system/openvpn-server@server.service.d/99-openvpn-resilience.conf
test ! -e /etc/systemd/system/openvpn-server@server-fallback.service.d/99-openvpn-resilience.conf
! iptables -t nat -S POSTROUTING | grep -q '10\.8\.0\.0/24'
! iptables -t nat -S POSTROUTING | grep -q '10\.9\.0\.0/24'

echo "ALL INTEGRATION CHECKS PASSED ON THIS IMAGE!"
EOF
