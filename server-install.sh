#!/usr/bin/env bash
# Install a WireGuard VPN server on this Linux machine.
# Run as root on the server:  sudo bash server-install.sh
#
# Custom settings (optional). Set them before you run the script:
#   WG_PORT=51820  UDP port the VPN listens on
#   WG_NET=10.8.0.0/24  private address range for the VPN
#   WG_SERVER_IP=10.8.0.1  server address inside the VPN
#   WG_DNS=1.1.1.1  DNS server clients use
#   WG_ENDPOINT=203.0.113.5  public IP or domain of this server (auto-detected if empty)
set -euo pipefail

WG_IF="${WG_IF:-wg0}"
WG_PORT="${WG_PORT:-51820}"
WG_NET="${WG_NET:-10.8.0.0/24}"
WG_SERVER_IP="${WG_SERVER_IP:-10.8.0.1}"
WG_DNS="${WG_DNS:-1.1.1.1}"
WG_ENDPOINT="${WG_ENDPOINT:-}"
WG_DIR=/etc/wireguard

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this script as root: sudo bash $0" >&2
  exit 1
fi

if [ -f "$WG_DIR/$WG_IF.conf" ]; then
  echo "VPN already installed: $WG_DIR/$WG_IF.conf"
  echo "Nothing changed."
  exit 0
fi

case "$WG_NET" in
  */*) WG_PREFIX="${WG_NET#*/}" ;;
  *) echo "WG_NET must look like 10.8.0.0/24." >&2; exit 1 ;;
esac

# Pick the network card that connects the server to the internet.
WAN_IF="$(ip route show default | awk '{print $5; exit}')"
if [ -z "$WAN_IF" ]; then
  echo "Cannot find the internet network card. Check the network of this server." >&2
  exit 1
fi

# Install the WireGuard tools.
if command -v apt-get >/dev/null 2>&1; then
  apt-get update -y
  DEBIAN_FRONTEND=noninteractive apt-get install -y wireguard wireguard-tools qrencode curl
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y wireguard-tools qrencode curl
else
  echo "Install these packages first: wireguard-tools qrencode curl" >&2
  exit 1
fi

# Find this server's public address if the user did not give one.
if [ -z "$WG_ENDPOINT" ]; then
  WG_ENDPOINT="$(curl -fsS --max-time 8 https://api.ipify.org || true)"
fi
if [ -z "$WG_ENDPOINT" ]; then
  echo "Could not detect the public IP. Set WG_ENDPOINT=<public IP or domain> and run again." >&2
  exit 1
fi

# Turn on packet forwarding between the VPN and the internet.
cat > /etc/sysctl.d/99-wireguard.conf <<EOF
net.ipv4.ip_forward=1
EOF
sysctl --system >/dev/null

# Make the server keys.
umask 077
install -d -m 700 "$WG_DIR"
install -d -m 700 "$WG_DIR/clients"
wg genkey > "$WG_DIR/server.key"
wg pubkey < "$WG_DIR/server.key" > "$WG_DIR/server.pub"

# Write the server config. iptables rules share the internet link with VPN clients.
cat > "$WG_DIR/$WG_IF.conf" <<EOF
[Interface]
Address = ${WG_SERVER_IP}/${WG_PREFIX}
ListenPort = ${WG_PORT}
PrivateKey = $(cat "$WG_DIR/server.key")
PostUp = iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -j ACCEPT; iptables -t nat -A POSTROUTING -o ${WAN_IF} -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -j ACCEPT; iptables -t nat -D POSTROUTING -o ${WAN_IF} -j MASQUERADE
EOF
chmod 600 "$WG_DIR/$WG_IF.conf"

# Save the settings for client-add.sh and client-remove.sh.
cat > "$WG_DIR/vpn-kit.env" <<EOF
WG_IF=${WG_IF}
WG_PORT=${WG_PORT}
WG_NET=${WG_NET}
WG_SERVER_IP=${WG_SERVER_IP}
WG_DNS=${WG_DNS}
WG_ENDPOINT=${WG_ENDPOINT}
EOF
chmod 600 "$WG_DIR/vpn-kit.env"

# Open the UDP port in the local firewall if one is active.
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
  ufw allow "${WG_PORT}/udp" >/dev/null
fi
if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
  firewall-cmd --permanent --add-port="${WG_PORT}/udp" >/dev/null
  firewall-cmd --reload >/dev/null
fi

# Start the VPN and start it again after a reboot.
systemctl enable --now "wg-quick@${WG_IF}"

echo
echo "VPN server is on."
echo "  Public address : ${WG_ENDPOINT}"
echo "  UDP port       : ${WG_PORT}"
echo "  VPN range      : ${WG_NET}"
echo
echo "Open UDP port ${WG_PORT} in your cloud firewall too (if your server is in the cloud)."
echo "Next step: sudo bash client-add.sh <device-name>"
