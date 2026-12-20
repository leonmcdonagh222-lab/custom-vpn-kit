# Custom VPN - Windows app
# One menu for WireGuard on Windows: install, import config, turn on/off,
# kill switch, auto-start on boot, status.
#
# Start with:  Run-VPN.cmd   (or: powershell -ExecutionPolicy Bypass -File windows-vpn.ps1)
# The script asks for administrator rights when it needs them.

param(
  [ValidateSet('Menu','Install','Import','Activate','Deactivate','KillSwitch','AutoStart','Status','Uninstall','Help')]
  [string]$Action = 'Menu',
  [string]$Name = '',
  [string]$File = '',
  [ValidateSet('On','Off')]
  [string]$State = 'On',
  [switch]$Elevated
)

$ErrorActionPreference = 'Stop'

$WgDir = Join-Path $env:ProgramFiles 'WireGuard'
$WgExe = Join-Path $WgDir 'wireguard.exe'
$WgCli = Join-Path $WgDir 'wg.exe'
$ConfigDir = Join-Path $env:LOCALAPPDATA 'WireGuard\Configurations'
$RulePrefix = 'FreeVPN-Kit'

function Test-Admin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  $p = New-Object Security.Principal.WindowsPrincipal($id)
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Show-Help {
  Write-Host @'
Custom VPN for Windows

Run Run-VPN.cmd to open the menu. The menu does these things:

  1. Install WireGuard      Get the free WireGuard app (winget or the official installer).
  2. Import a config file   Copy a .conf file into the WireGuard config folder.
  3. Turn VPN on            Start a tunnel.
  4. Turn VPN off           Stop a tunnel.
  5. Kill switch on/off     Block all traffic that does not use the tunnel.
  6. Auto-start on boot     Start the tunnel when Windows starts.
  7. Show status            Tunnel state and your public IP.
  8. Remove tunnels         Delete all tunnels of this app from the VPN service.
  9. Quit

Command line:
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action Status
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action Import   -File C:\path\to\device.conf
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action Activate -Name laptop
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action Deactivate -Name laptop
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action KillSwitch -State On
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action KillSwitch -State Off
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action AutoStart -Name laptop -State On
  powershell -ExecutionPolicy Bypass -File windows-vpn.ps1 -Action Uninstall

You need a VPN config file (.conf) from your own server.
The README.md file of the server kit shows how to make one.
'@
}

function Install-WireGuard {
  if (Test-Path $WgExe) {
    Write-Host 'WireGuard is already installed.'
    return
  }
  Write-Host 'Installing WireGuard...'
  $winget = Get-Command winget -ErrorAction SilentlyContinue
  if ($winget) {
    & winget install --id WireGuard.WireGuard -e --accept-source-agreements --accept-package-agreements --silent
    if (Test-Path $WgExe) {
      Write-Host 'WireGuard installed.'
      return
    }
  }
  Write-Host 'winget did not work. Downloading the official installer...'
  $url = 'https://download.wireguard.com/windows-client/wireguard-installer.exe'
  $out = Join-Path $env:TEMP 'wireguard-installer.exe'
  try {
    Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing
    Start-Process -FilePath $out -ArgumentList '/S' -Wait
  } catch {
    Write-Host "Download failed: $($_.Exception.Message)"
  }
  if (Test-Path $WgExe) {
    Write-Host 'WireGuard installed.'
  } else {
    Write-Host 'WireGuard is not installed. Install it by hand from https://www.wireguard.com/install/'
  }
}

function Get-TunnelNames {
  if (-not (Test-Path $ConfigDir)) { return @() }
  return @(Get-ChildItem -LiteralPath $ConfigDir -Filter '*.conf' -ErrorAction SilentlyContinue |
    ForEach-Object { $_.BaseName })
}

function Read-TunnelName {
  param([string]$Given)
  if (-not [string]::IsNullOrWhiteSpace($Given)) { return $Given }
  $names = Get-TunnelNames
  if ($names.Count -eq 1) { return $names[0] }
  if ($names.Count -eq 0) { throw "No VPN config files found in $ConfigDir. Import one first." }
  for ($i = 0; $i -lt $names.Count; $i++) {
    Write-Host ("  {0}. {1}" -f ($i + 1), $names[$i])
  }
  $pick = Read-Host 'Tunnel number'
  $index = 0
  if (-not [int]::TryParse($pick, [ref]$index) -or $index -lt 1 -or $index -gt $names.Count) {
    throw 'Wrong tunnel number.'
  }
  return $names[$index - 1]
}

function Import-Config {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Read-Host 'Path of the .conf file' }
  $Path = $Path.Trim().Trim('"')
  if (-not (Test-Path -LiteralPath $Path)) { throw "File not found: $Path" }
  $raw = Get-Content -LiteralPath $Path -Raw
  if ($raw -notmatch '(?m)^\s*\[Interface\]' -or $raw -notmatch '(?m)^\s*\[Peer\]') {
    throw 'This is not a WireGuard config file (.conf).'
  }
  $tunnel = [IO.Path]::GetFileNameWithoutExtension($Path)
  if ($tunnel -notmatch '^[A-Za-z0-9_.-]+$') {
    throw 'The file name can use only letters, numbers, dot, - and _.'
  }
  New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
  $dest = Join-Path $ConfigDir "$tunnel.conf"
  Copy-Item -LiteralPath $Path -Destination $dest -Force
  Write-Host "Config imported as tunnel '$tunnel'."
  Write-Host 'Turn it on with "Turn VPN on".'
}

function Start-Tunnel {
  param([string]$Tunnel)
  if (-not (Test-Path $WgExe)) { throw 'WireGuard is not installed. Choose "Install WireGuard" first.' }
  $Tunnel = Read-TunnelName -Given $Tunnel
  if ($Tunnel -notmatch '^[A-Za-z0-9_.-]+$') { throw 'Wrong tunnel name.' }
  $conf = Join-Path $ConfigDir "$Tunnel.conf"
  if (-not (Test-Path -LiteralPath $conf)) { throw "No config file for tunnel '$Tunnel'." }
  $svcName = "WireGuardTunnel`$$Tunnel"
  if (Get-Service -Name $svcName -ErrorAction SilentlyContinue) {
    Start-Process -FilePath $WgExe -ArgumentList "/uninstalltunnelservice $Tunnel" -Wait | Out-Null
  }
  $p = Start-Process -FilePath $WgExe -ArgumentList "/installtunnelservice `"$conf`"" -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw 'WireGuard did not start the tunnel. Check the config file.' }
  Write-Host "Tunnel '$Tunnel' is on."
}

function Stop-Tunnel {
  param([string]$Tunnel)
  if (-not (Test-Path $WgExe)) { throw 'WireGuard is not installed.' }
  $Tunnel = Read-TunnelName -Given $Tunnel
  Disable-KillSwitch
  $svcName = "WireGuardTunnel`$$Tunnel"
  if (-not (Get-Service -Name $svcName -ErrorAction SilentlyContinue)) {
    Write-Host "Tunnel '$Tunnel' is not on."
    return
  }
  $p = Start-Process -FilePath $WgExe -ArgumentList "/uninstalltunnelservice $Tunnel" -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw 'WireGuard did not stop the tunnel.' }
  Write-Host "Tunnel '$Tunnel' is off."
}

function Remove-KillSwitchRules {
  Get-NetFirewallRule -DisplayName "$RulePrefix*" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
}

function Disable-KillSwitch {
  Remove-KillSwitchRules
  Set-NetFirewallProfile -Profile Domain,Private,Public -DefaultOutboundAction Allow
  Write-Host 'Kill switch is off.'
}

function Enable-KillSwitch {
  if (-not (Test-Path $WgExe)) { throw 'WireGuard is not installed.' }
  $adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue |
    Where-Object { $_.InterfaceDescription -match 'WireGuard|Wintun' })
  if ($adapters.Count -eq 0) {
    throw 'Turn the VPN on first. The kill switch needs an active tunnel.'
  }
  Remove-KillSwitchRules
  New-NetFirewallRule -DisplayName "$RulePrefix Allow WireGuard" -Direction Outbound -Action Allow -Program $WgExe -Profile Any | Out-Null
  if (Test-Path $WgCli) {
    New-NetFirewallRule -DisplayName "$RulePrefix Allow wg" -Direction Outbound -Action Allow -Program $WgCli -Profile Any | Out-Null
  }
  foreach ($a in $adapters) {
    New-NetFirewallRule -DisplayName "$RulePrefix Allow tunnel" -Direction Outbound -Action Allow -InterfaceAlias $a.Name -Profile Any | Out-Null
  }
  New-NetFirewallRule -DisplayName "$RulePrefix Allow local network" -Direction Outbound -Action Allow -RemoteAddress LocalSubnet -Profile Any | Out-Null
  New-NetFirewallRule -DisplayName "$RulePrefix Allow DHCP" -Direction Outbound -Action Allow -Protocol UDP -LocalPort 68 -RemotePort 67 -Profile Any | Out-Null
  Set-NetFirewallProfile -Profile Domain,Private,Public -DefaultOutboundAction Block
  Write-Host 'Kill switch is on. All internet traffic must use the VPN now.'
  Write-Host 'If the tunnel stops, the internet stops too.'
  Write-Host 'To undo: run Run-VPN.cmd and choose "Kill switch off".'
}

function Set-TunnelAutoStart {
  param([string]$Tunnel, [string]$OnOff)
  $Tunnel = Read-TunnelName -Given $Tunnel
  $svcName = "WireGuardTunnel`$$Tunnel"
  $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
  if (-not $svc) { throw "Tunnel '$Tunnel' is not on. Turn it on first." }
  if ($OnOff -eq 'On') {
    Set-Service -Name $svcName -StartupType Automatic
    Write-Host "Tunnel '$Tunnel' starts again when Windows starts."
  } else {
    Set-Service -Name $svcName -StartupType Manual
    Write-Host "Tunnel '$Tunnel' does not start when Windows starts."
  }
}

function Show-Status {
  Write-Host 'Custom VPN status'
  $services = @(Get-Service -Name 'WireGuardTunnel$*' -ErrorAction SilentlyContinue)
  if ($services.Count -eq 0) {
    Write-Host '  Tunnels : none active'
  } else {
    foreach ($s in $services) {
      Write-Host ("  Tunnel  : {0} ({1})" -f $s.Name.Replace('WireGuardTunnel$', ''), $s.Status)
    }
  }
  try {
    $rules = @(Get-NetFirewallRule -DisplayName "$RulePrefix*" -ErrorAction SilentlyContinue)
    $profile = Get-NetFirewallProfile -Profile Domain -ErrorAction SilentlyContinue
    $state = 'off'
    if ($rules.Count -gt 0 -and $profile -and $profile.DefaultOutboundAction -eq 'Block') { $state = 'ON' }
    Write-Host "  Kill switch : $state"
  } catch {
    Write-Host '  Kill switch : unknown (needs administrator rights)'
  }
  try {
    $ip = Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 8
    Write-Host "  Public IP   : $ip"
  } catch {
    Write-Host '  Public IP   : cannot check now'
  }
}

function Remove-AllTunnels {
  Disable-KillSwitch
  if (Test-Path $WgExe) {
    $services = @(Get-Service -Name 'WireGuardTunnel$*' -ErrorAction SilentlyContinue)
    foreach ($s in $services) {
      $t = $s.Name.Replace('WireGuardTunnel$', '')
      Start-Process -FilePath $WgExe -ArgumentList "/uninstalltunnelservice $t" -Wait | Out-Null
    }
  }
  Write-Host 'All tunnels removed. WireGuard stays installed.'
}

function Raise-Admin {
  $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action {1} -Elevated' -f $PSCommandPath, $Action
  if ($Name) { $argLine += ' -Name "{0}"' -f $Name }
  if ($File) { $argLine += ' -File "{0}"' -f $File }
  if ($Action -eq 'KillSwitch') { $argLine += ' -State {0}' -f $State }
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine | Out-Null
}

function Invoke-Menu {
  while ($true) {
    Write-Host ''
    Write-Host '===== Custom VPN (WireGuard) ====='
    Write-Host '  1. Install WireGuard'
    Write-Host '  2. Import a VPN config file (.conf)'
    Write-Host '  3. Turn VPN on'
    Write-Host '  4. Turn VPN off'
    Write-Host '  5. Kill switch: on/off'
    Write-Host '  6. Auto-start on boot: on/off'
    Write-Host '  7. Show status'
    Write-Host '  8. Remove all tunnels'
    Write-Host '  9. Quit'
    $choice = Read-Host 'Choose a number'
    try {
      switch ($choice) {
        '1' { Install-WireGuard }
        '2' { Import-Config -Path '' }
        '3' { Start-Tunnel -Tunnel '' }
        '4' { Stop-Tunnel -Tunnel '' }
        '5' {
          $ans = Read-Host 'Type ON or OFF'
          if ($ans -match '^(?i)on$') { Enable-KillSwitch } else { Disable-KillSwitch }
        }
        '6' {
          $t = Read-TunnelName -Given ''
          $ans = Read-Host 'Type ON or OFF'
          if ($ans -match '^(?i)on$') { Set-TunnelAutoStart -Tunnel $t -OnOff 'On' } else { Set-TunnelAutoStart -Tunnel $t -OnOff 'Off' }
        }
        '7' { Show-Status }
        '8' { Remove-AllTunnels }
        '9' { return }
        default { Write-Host 'Type a number from 1 to 9.' }
      }
    } catch {
      Write-Host ("Error: {0}" -f $_.Exception.Message)
    }
  }
}

# ---- main ----
$needsAdmin = @('Menu','Install','Import','Activate','Deactivate','KillSwitch','AutoStart','Uninstall') -contains $Action
if ($needsAdmin -and -not (Test-Admin)) {
  Raise-Admin
  exit
}

try {
  switch ($Action) {
    'Help'       { Show-Help }
    'Status'     { Show-Status }
    'Install'    { Install-WireGuard }
    'Import'     { Import-Config -Path $File }
    'Activate'   { Start-Tunnel -Tunnel $Name }
    'Deactivate' { Stop-Tunnel -Tunnel $Name }
    'KillSwitch' { if ($State -eq 'On') { Enable-KillSwitch } else { Disable-KillSwitch } }
    'AutoStart'  { Set-TunnelAutoStart -Tunnel $Name -OnOff $State }
    'Uninstall'  { Remove-AllTunnels }
    'Menu'       { Invoke-Menu }
  }
} catch {
  Write-Host ("Error: {0}" -f $_.Exception.Message)
} finally {
  if ($Elevated -and $Action -ne 'Menu') {
    Write-Host ''
    Read-Host 'Press Enter to close'
  }
}
