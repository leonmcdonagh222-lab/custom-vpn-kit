#!/usr/bin/env bash
# Add a client device to the VPN.
# Run as root on the server:  sudo bash client-add.sh <device-name>
# Example:  sudo bash client-add.sh laptop
set -euo pipefail

WG_DIR=/etc/wireguard
ENV_FILE="$WG_DIR/vpn-kit.env"
NAME="${1:-}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this script as root: sudo bash $0 <device-name>" >&2
  exit 1
fi
if [ ! -f "$ENV_FILE" ]; then
  echo "VPN is not installed. Run: sudo bash server-install.sh" >&2
  exit 1
fi
if [ -z "$NAME" ]; then
  echo "Usage: sudo bash $0 <device-name>" >&2
  exit 1
fi
if ! printf '%s' "$NAME" | grep -Eq '^[A-Za-z0-9_-]+$'; then
  echo "Device name can use only letters, numbers, - and _." >&2
  exit 1
fi

# shellcheck disable=SC1090
. "$ENV_FILE"

SERVER_CONF="$WG_DIR/$WG_IF.conf"
CLIENT_DIR="$WG_DIR/clients"
CLIENT_CONF="$CLIENT_DIR/$NAME.conf"
CLIENT_PUB_FILE="$CLIENT_DIR/$NAME.pub"
WG_PREFIX="${WG_NET#*/}"

if [ -f "$CLIENT_CONF" ]; then
  echo "Device '$NAME' already exists. Use a new name, or remove it first." >&2
  exit 1
fi

if [ -z "${WG_ENDPOINT:-}" ]; then
  WG_ENDPOINT="$(curl -fsS --max-time 8 https://api.ipify.org || true)"
fi
if [ -z "${WG_ENDPOINT:-}" ]; then
  echo "No server address. Add WG_ENDPOINT=<public IP or domain> to $ENV_FILE." >&2
  exit 1
fi

# Find a free address in the VPN range.
BASE_IP="${WG_SERVER_IP%.*}"
CLIENT_IP=""
for i in $(seq 2 254); do
  CANDIDATE="${BASE_IP}.${i}"
  if [ "$CANDIDATE" = "$WG_SERVER_IP" ]; then
    continue
  fi
  if grep -q "AllowedIPs = ${CANDIDATE}/32" "$SERVER_CONF"; then
    continue
  fi
  CLIENT_IP="$CANDIDATE"
  break
done
if [ -z "$CLIENT_IP" ]; then
  echo "No free address in ${WG_NET}. The VPN range is full." >&2
  exit 1
fi

# Make the keys for this device.
umask 077
CLIENT_PRIVATE="$(wg genkey)"
CLIENT_PUBLIC="$(printf '%s' "$CLIENT_PRIVATE" | wg pubkey)"
CLIENT_PSK="$(wg genpsk)"
SERVER_PUBLIC="$(cat "$WG_DIR/server.pub")"
printf '%s\n' "$CLIENT_PUBLIC" > "$CLIENT_PUB_FILE"

# Add the device to the server config.
cat >> "$SERVER_CONF" <<EOF

[Peer]
# client: ${NAME}
PublicKey = ${CLIENT_PUBLIC}
PresharedKey = ${CLIENT_PSK}
AllowedIPs = ${CLIENT_IP}/32
EOF

# Load the new device now, without a restart.
wg syncconf "$WG_IF" <(wg-quick strip "$WG_IF")

# Write the device config file. All traffic now goes through the VPN.
cat > "$CLIENT_CONF" <<EOF
[Interface]
PrivateKey = ${CLIENT_PRIVATE}
Address = ${CLIENT_IP}/${WG_PREFIX}
DNS = ${WG_DNS}

[Peer]
PublicKey = ${SERVER_PUBLIC}
PresharedKey = ${CLIENT_PSK}
Endpoint = ${WG_ENDPOINT}:${WG_PORT}
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
EOF
chmod 600 "$CLIENT_CONF"

echo
echo "Device '${NAME}' is ready. Address: ${CLIENT_IP}"
echo "Config file: ${CLIENT_CONF}"
echo
echo "----- copy from here -----"
cat "$CLIENT_CONF"
echo "----- copy to here -----"
echo
if command -v qrencode >/dev/null 2>&1; then
  echo "QR code for the WireGuard phone app:"
  qrencode -t ansiutf8 < "$CLIENT_CONF"
fi
echo "To get the file on your PC:  sudo cat ${CLIENT_CONF}"
