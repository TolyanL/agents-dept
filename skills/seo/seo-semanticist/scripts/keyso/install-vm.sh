#!/usr/bin/env bash
# Install the Keys.so bridge inside the Win11 VM (run from the repo root).
set -euo pipefail

VM="${KEYSO_VM_HOST:-keyso-vm}"
SHARED="${KEYSO_SHARED:-/home/tolyan/My/VirtualBox/Shared}"
SRC="$(cd "$(dirname "$0")" && pwd)"

mkdir -p "$SHARED/keyso-bridge"
cp "$SRC/bridge.py" "$SRC/config.json" "$SHARED/keyso-bridge/"

cat > "$SHARED/keyso-bridge/vm-install.ps1" <<'PS1'
$ErrorActionPreference = 'Stop'
$src = 'Z:\keyso-bridge'
$dst = 'C:\Tools\keyso-bridge'
New-Item -ItemType Directory -Path $dst -Force | Out-Null
New-Item -ItemType Directory -Path "$dst\state" -Force | Out-Null
New-Item -ItemType Directory -Path "$dst\log" -Force | Out-Null
Copy-Item "$src\bridge.py" $dst -Force
Copy-Item "$src\config.json" $dst -Force

Get-Process python -ErrorAction SilentlyContinue | Where-Object { $_.Path -like 'C:\Tools\py\*' } | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

$action = New-ScheduledTaskAction -Execute 'C:\Tools\py\python.exe' -Argument "`"$dst\bridge.py`"" -WorkingDirectory $dst
$principal = New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\$env:USERNAME" -LogonType Interactive
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName 'KeysoBridge' -Action $action -Principal $principal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName 'KeysoBridge'
Start-Sleep -Seconds 4

$conn = Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue
if ($conn) { 'bridge: listening on 127.0.0.1:8765' } else { 'bridge: NOT listening' }
try {
  $h = Invoke-RestMethod 'http://127.0.0.1:8765/health' -TimeoutSec 10
  'health: ok=' + $h.ok + ' browser=' + $h.browser + ' browser_ok=' + $h.browser_ok
} catch { 'health: failed ' + $_.Exception.Message }
PS1

scp -q "$SHARED/keyso-bridge/vm-install.ps1" "$VM:C:/Tools/vm-install.ps1" 2>/dev/null || true
ssh -o BatchMode=yes "$VM" 'powershell -NoProfile -ExecutionPolicy Bypass -File \\VBoxSvr\Shared\keyso-bridge\vm-install.ps1'
