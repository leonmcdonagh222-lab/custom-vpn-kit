# Custom WireGuard VPN kit

This kit makes a private VPN with free, open-source software (WireGuard).
You need a Linux machine that you control and that has a public IP address.
For example: a small VPS, a free-tier cloud machine, or a home server with port forwarding.
The software is free. The server may cost money.

## Files

- `server-install.sh` - install the VPN server on the Linux machine.
- `client-add.sh` - add a device (PC, phone, laptop) and make its config.
- `client-remove.sh` - remove a device and its keys.
- `Run-VPN.cmd`, `windows-vpn.ps1` - the Windows app (see `README-Windows.md`).

## Step 1: Install the server

Copy the three `.sh` files to the server, then run:

```bash
sudo bash server-install.sh
```

The script installs WireGuard, makes the server keys, turns on IP forwarding,
opens the UDP port in the local firewall, and starts the VPN on boot.

If your server is in the cloud, also open the UDP port in the cloud firewall.

### Custom settings

Set these before the script, for example:

```bash
sudo WG_PORT=51821 WG_DNS=9.9.9.9 WG_NET=10.9.0.0/24 bash server-install.sh
```

| Name | Default | Use |
| --- | --- | --- |
| `WG_PORT` | `51820` | UDP port of the VPN |
| `WG_NET` | `10.8.0.0/24` | private address range |
| `WG_SERVER_IP` | `10.8.0.1` | server address in the VPN |
| `WG_DNS` | `1.1.1.1` | DNS server for devices |
| `WG_ENDPOINT` | auto-detected public IP | public IP or domain of the server |

The settings are saved in `/etc/wireguard/vpn-kit.env`.

## Step 2: Add a device

Run on the server:

```bash
sudo bash client-add.sh laptop
```

The script shows the config file and a QR code.
The config contains a private key, so share it only with that device.

## Step 3: Connect

1. Install the free WireGuard app on the device (Windows, macOS, Linux, Android, iOS).
2. Add a tunnel: import the `.conf` file, or scan the QR code on a phone.
3. Turn the tunnel on.
4. Check your new IP:

```bash
curl https://api.ipify.org
```

It must show the public IP of your server.

## Step 4: Remove a device

```bash
sudo bash client-remove.sh laptop
```

This removes the device from the server and deletes its config and keys.

## Notes

- The VPN sends all traffic of the device through the server.
- Keep the server updated (`apt upgrade` or `dnf upgrade`).
- Only UDP port `WG_PORT` must be open on the server.
