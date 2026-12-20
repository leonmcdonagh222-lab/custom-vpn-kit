#!/usr/bin/env bash
# Remove a client device from the VPN.
# Run as root on the server:  sudo bash client-remove.sh <device-name>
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

if [ ! -f "$CLIENT_CONF" ]; then
  echo "Device '$NAME' does not exist." >&2
  exit 1
fi

# Remove the [Peer] block of this device from the server config.
TMP_FILE="$(mktemp)"
awk -v name="$NAME" 'BEGIN { RS=""; ORS="\n\n" } $0 !~ ("# client: " name "\n") { print }' \
  "$SERVER_CONF" > "$TMP_FILE"
cat "$TMP_FILE" > "$SERVER_CONF"
rm -f "$TMP_FILE"

# Remove the device key from the running VPN.
if [ -f "$CLIENT_PUB_FILE" ]; then
  wg set "$WG_IF" peer "$(cat "$CLIENT_PUB_FILE")" remove
fi

rm -f "$CLIENT_CONF" "$CLIENT_PUB_FILE"
echo "Device '${NAME}' removed. Its config file and keys are deleted."
