# Custom VPN for Windows

This is the Windows part of the kit. It uses the free WireGuard app.
It does not give you a VPN server. You still need a config file (`.conf`)
from a server you control, for example the Linux server in this kit
(see `README.md`).

## Start

1. Download the zip file from this page: click **Code**, then **Download ZIP**.
2. Unzip it.
3. Double-click `Run-VPN.cmd`.
4. Click **Yes** when Windows asks for administrator rights.

## What the menu does

| Number | Action | Use |
| --- | --- | --- |
| 1 | Install WireGuard | Gets the free WireGuard app. It tries `winget` first, then the official installer. |
| 2 | Import a config file | Copies your `.conf` file so WireGuard can use it. |
| 3 | Turn VPN on | Sends all your traffic through the tunnel. |
| 4 | Turn VPN off | Stops the tunnel and turns the kill switch off. |
| 5 | Kill switch | Blocks all internet traffic that does not go through the VPN. |
| 6 | Auto-start on boot | Starts the tunnel again when Windows starts. |
| 7 | Show status | Shows tunnel state, kill switch state and your public IP. |
| 8 | Remove all tunnels | Stops and deletes all tunnels. WireGuard stays installed. |
| 9 | Quit | Closes the menu. |

## Power features

- **All traffic through the VPN.** The config uses `AllowedIPs = 0.0.0.0/0`.
- **Kill switch.** Turn it on after the tunnel is on. If the tunnel stops, the
  internet stops too, so your real IP does not leak. Turn it off to get the
  internet back without the VPN.
- **Auto-start.** The tunnel starts when Windows starts.
- **Several tunnels.** Import many `.conf` files and pick one by name.
- **Command line.** Every menu action also works from a script. Run:

```powershell
powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action Help
```

## If the internet stops after the kill switch

Run `Run-VPN.cmd` and choose **5**, then type **OFF**.
Or run this in PowerShell as administrator:

```powershell
powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action KillSwitch -State Off
```

This sets outbound firewall rules back to allow and deletes the rules named
`FreeVPN-Kit *`.

## Files

- `Run-VPN.cmd` - opens the menu.
- `windows-vpn.ps1` - the app.
- `server-install.sh`, `client-add.sh`, `client-remove.sh`, `README.md` - the Linux server kit that makes `.conf` files.
