$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$StageZipDir = Join-Path $env:TEMP ("scr01_zip_stage_" + $PID)
$PayloadZip = Join-Path $Root "src\payload.zip"
$OutExe = Join-Path $Root "SCR01_Audio_Installer.exe"
$Csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path $Csc)) {
    throw "csc.exe not found at $Csc"
}

$AdbDir = Join-Path $Root "adb"
if (-not (Test-Path (Join-Path $AdbDir "adb.exe"))) {
    $FoundAdb = $null
    if (Test-Path "C:\adb.exe") {
        $FoundAdb = "C:\"
    } else {
        $Cmd = Get-Command adb.exe -ErrorAction SilentlyContinue
        if ($Cmd) { $FoundAdb = Split-Path -Parent $Cmd.Source }
    }
    if (-not $FoundAdb) {
        throw "adb.exe not found in .\adb\, C:\, or PATH."
    }
    $AdbDir = $FoundAdb
}

try {
    if (Test-Path $StageZipDir) { Remove-Item $StageZipDir -Recurse -Force }
    $StageAdb = Join-Path $StageZipDir "adb"
    New-Item -ItemType Directory -Force -Path $StageZipDir, $StageAdb | Out-Null

    foreach ($bin in @("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll")) {
        $p = Join-Path $AdbDir $bin
        if (Test-Path $p) { Copy-Item $p $StageAdb -Force }
    }
    Copy-Item (Join-Path $Root "payload") $StageZipDir -Recurse -Force

    if (Test-Path $PayloadZip) { Remove-Item $PayloadZip -Force }
    Compress-Archive -Path (Join-Path $StageZipDir "*") -DestinationPath $PayloadZip -CompressionLevel Optimal

    $Net4RefDir = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
    & $Csc /nologo /optimize+ /platform:anycpu /target:exe `
        "/out:$OutExe" `
        "/lib:$Net4RefDir" `
        /r:System.IO.Compression.dll `
        /r:System.IO.Compression.FileSystem.dll `
        "/resource:$PayloadZip,SCR01AudioInstaller.payload.zip" `
        (Join-Path $Root "src\Program.cs")

    if ($LASTEXITCODE -ne 0) {
        throw "csc.exe failed with exit code $LASTEXITCODE"
    }

    Write-Host "Built: $OutExe ($([math]::Round((Get-Item $OutExe).Length / 1MB, 2)) MB)"
}
finally {
    if (Test-Path $StageZipDir) { Remove-Item $StageZipDir -Recurse -Force }
    if (Test-Path $PayloadZip) { Remove-Item $PayloadZip -Force }
}
