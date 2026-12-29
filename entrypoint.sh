#!/bin/sh
set -e

: "${RADIUS_SERVER:?RADIUS_SERVER is required}"
: "${RADIUS_SECRET:?RADIUS_SECRET is required}"

# radcli client config, rebuilt from env on every start
mkdir -p /etc/radcli
cat > /etc/radcli/radiusclient.conf <<EOF
nas-identifier ${RADIUS_NAS_IDENTIFIER:-ocserv}
authserver ${RADIUS_SERVER}:${RADIUS_AUTH_PORT:-1812}
acctserver ${RADIUS_SERVER}:${RADIUS_ACCT_PORT:-1813}
servers /etc/radcli/servers
dictionary /etc/radcli/dictionary
default_realm
radius_timeout ${RADIUS_TIMEOUT:-10}
radius_retries ${RADIUS_RETRIES:-3}
bindaddr *
require-message-authenticator ${RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR:-yes}
EOF
printf '%s %s\n' "$RADIUS_SERVER" "$RADIUS_SECRET" > /etc/radcli/servers
chmod 600 /etc/radcli/servers

# Listen on the published port: ocserv tells clients to use its own udp-port
# for DTLS, so it must match the port reachable from outside.
sed -i -E "s/^(tcp|udp)-port = .*/\1-port = ${VPN_PORT:-443}/" /etc/ocserv/ocserv.conf

# Self-signed cert if none mounted
CERT_DIR=/etc/ocserv/certs
if [ ! -f "$CERT_DIR/server-cert.pem" ]; then
  mkdir -p "$CERT_DIR"
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -subj "/CN=${VPN_DOMAIN:-vpn.example.com}" \
    -keyout "$CERT_DIR/server-key.pem" -out "$CERT_DIR/server-cert.pem"
fi

# NAT VPN clients out through the container interface
iptables -t nat -C POSTROUTING -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -j MASQUERADE

mkdir -p /dev/net
[ -c /dev/net/tun ] || mknod /dev/net/tun c 10 200

exec ocserv -f -c /etc/ocserv/ocserv.conf
