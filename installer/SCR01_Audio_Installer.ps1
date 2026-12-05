param(
    [ValidateSet("install", "status", "uninstall", "menu")]
    [string]$Action = "menu",
    [string]$Serial = ""
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Adb = Join-Path $Root "adb\adb.exe"
if (-not (Test-Path $Adb)) {
    $cmd = Get-Command adb.exe -ErrorAction SilentlyContinue
    if ($cmd) { $Adb = $cmd.Source }
    elseif (Test-Path "C:\adb.exe") { $Adb = "C:\adb.exe" }
    else { throw "adb.exe not found." }
}
$Payload = Join-Path $Root "payload"

function Get-TargetDevice {
    if ($Serial) { return $Serial }
    while ($true) {
        $lines = & $Adb devices 2>&1
        $online = @()
        $unauth = @()
        foreach ($l in $lines) {
            $t = $l.Trim()
            if ($t -match '^([^\s]+)\s+device$') { $online += $Matches[1] }
            elseif ($t -match '^([^\s]+)\s+unauthorized$') { $unauth += $Matches[1] }
        }
        if ($online.Count -eq 1) {
            Write-Host "[INFO] Selected device: $($online[0])"
            return $online[0]
        }
        if ($online.Count -gt 1) {
            Write-Host "`nMultiple ADB devices found:"
            for ($i = 0; $i -lt $online.Count; $i++) {
                $m = (& $Adb -s $online[$i] shell getprop ro.product.model 2>$null).Trim()
                Write-Host "  [$($i+1)] $($online[$i]) ($m)"
            }
            $pick = Read-Host "Choose [1-$($online.Count)]"
            $idx = 0
            if ([int]::TryParse($pick, [ref]$idx) -and $idx -ge 1 -and $idx -le $online.Count) {
                return $online[$idx - 1]
            }
            continue
        }
        Write-Warning "No ready ADB device found."
        if ($unauth.Count -gt 0) {
            Write-Host "Unauthorized: $($unauth -join ', '). Allow USB debugging on SCR01."
        }
        $r = Read-Host "Press Enter to retry (or type q to cancel)"
        if ($r -eq "q") { return $null }
    }
}

function Test-DeviceRoot([string]$Dev) {
    $ping = & $Adb -s $Dev shell "echo ADB_OK" 2>&1
    if ($LASTEXITCODE -ne 0 -or ($ping -join " ") -notmatch "ADB_OK") {
        Write-Error "Device $Dev is unreachable over ADB (disconnected or stale Wi-Fi ADB)."
        return $false
    }
    $out = & $Adb -s $Dev shell "su -c id" 2>&1
    if ($LASTEXITCODE -eq 0 -and ($out -join " ") -match "uid=0") {
        return $true
    }
    Write-Error "Root ('su') not active on $Dev. Wait ~60s after boot or open SCRoot first."
    return $false
}

function Invoke-Action([string]$Dev, [string]$Act) {
    if (-not (Test-DeviceRoot $Dev)) { return }
    if ($Act -eq "install") {
        Write-Host "`n[1/3] Staging payload to /data/local/tmp/scr01_audio_stage ..."
        & $Adb -s $Dev shell "mkdir -p /data/local/tmp/scr01_audio_stage" | Out-Null
        foreach ($f in @("module.prop", "boot-completed.sh", "audio_policy_configuration_sec.xml", "device_install.sh")) {
            Write-Host "  push $f"
            & $Adb -s $Dev push (Join-Path $Payload $f) "/data/local/tmp/scr01_audio_stage/$f" | Out-Null
        }
        foreach ($k in @("snd-hwdep.ko", "snd-usbmidi-lib.ko", "snd-usb-audio.ko")) {
            Write-Host "  push kmod/$k"
            & $Adb -s $Dev push (Join-Path $Payload "kmod\$k") "/data/local/tmp/scr01_audio_stage/$k" | Out-Null
        }
        Write-Host "`n[2/3] Running device_install.sh ..."
        & $Adb -s $Dev shell "su -c 'sh /data/local/tmp/scr01_audio_stage/device_install.sh'"
    }
    elseif ($Act -eq "status") {
        & $Adb -s $Dev push (Join-Path $Payload "device_status.sh") "/data/local/tmp/scr01_status.sh" | Out-Null
        & $Adb -s $Dev shell "su -c 'sh /data/local/tmp/scr01_status.sh; rm -f /data/local/tmp/scr01_status.sh'"
    }
    elseif ($Act -eq "uninstall") {
        $confirm = Read-Host "Confirm uninstall scr01_audio_policy from $Dev? [y/N]"
        if ($confirm -notin @("y", "Y", "yes", "YES")) { return }
        & $Adb -s $Dev push (Join-Path $Payload "device_uninstall.sh") "/data/local/tmp/scr01_uninstall.sh" | Out-Null
        & $Adb -s $Dev shell "su -c 'sh /data/local/tmp/scr01_uninstall.sh; rm -f /data/local/tmp/scr01_uninstall.sh'"
    }
}

if ($Action -ne "menu") {
    $d = Get-TargetDevice
    if ($d) { Invoke-Action $d $Action }
    exit 0
}

while ($true) {
    Write-Host "======================================================="
    Write-Host "   Samsung SCR01 Audio Installer (Script Mode)         "
    Write-Host "======================================================="
    Write-Host "  [1] Install / Update & Activate Audio Module"
    Write-Host "  [2] Check Device Audio & Root Status"
    Write-Host "  [3] Uninstall Module"
    Write-Host "  [0] Exit"
    $c = (Read-Host "`nSelect [1/2/3/0]").Trim()
    if ($c -eq "0") { break }
    $act = switch ($c) { "1" { "install" } "2" { "status" } "3" { "uninstall" } default { $null } }
    if ($act) {
        $d = Get-TargetDevice
        if ($d) { Invoke-Action $d $act }
        Read-Host "`nPress Enter to continue"
    }
}
