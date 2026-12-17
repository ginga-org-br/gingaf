param(
    [Parameter(Position = 0)]
    [ValidateSet("up", "down", "status", "build")]
    [string]$Action = "up",

    [string]$Avd = "",
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$ApkPath = Join-Path $RootDir "build\app\outputs\flutter-apk\app-release.apk"
$AppId = "com.example.gingaf"
$MainActivity = "$AppId/.MainActivity"
$VrPort = 5554
$AccPort = 5556
$VrSerial = "emulator-$VrPort"
$AccSerial = "emulator-$AccPort"
$AdbPort = 5038
$DiscoveryUrl = "http://10.0.2.2:44643"

function Resolve-AndroidTool {
    param([string]$RelativePath, [string]$FallbackName)

    $candidates = @()
    if ($env:ANDROID_SDK_ROOT) { $candidates += (Join-Path $env:ANDROID_SDK_ROOT $RelativePath) }
    if ($env:ANDROID_HOME) { $candidates += (Join-Path $env:ANDROID_HOME $RelativePath) }
    $candidates += "C:\Android\$RelativePath"
    if ($env:LOCALAPPDATA) { $candidates += (Join-Path $env:LOCALAPPDATA "Android\Sdk\$RelativePath") }
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    $cmd = Get-Command $FallbackName -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw "Could not find $FallbackName."
}

$AdbExe = Resolve-AndroidTool -RelativePath "platform-tools\adb.exe" -FallbackName "adb.exe"
$EmulatorExe = Resolve-AndroidTool -RelativePath "emulator\emulator.exe" -FallbackName "emulator.exe"
$env:ANDROID_ADB_SERVER_PORT = "$AdbPort"

function Invoke-Adb {
    param([string[]]$Arguments)
    & $AdbExe -P $AdbPort @Arguments
}

function Ensure-AdbServer {
    $listening = $false
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        if ($client.BeginConnect("127.0.0.1", $AdbPort, $null, $null).AsyncWaitHandle.WaitOne(300)) {
            $listening = $true
        }
        $client.Close()
    } catch {}

    if (-not $listening) {
        Start-Process -FilePath $AdbExe -ArgumentList @("-P", "$AdbPort", "nodaemon", "server") -WindowStyle Hidden | Out-Null
        Start-Sleep -Seconds 1
    }
}

function Get-OnlineSerials {
    $serials = @()
    foreach ($line in (Invoke-Adb @("devices") 2>$null)) {
        if ($line -match "^(\S+)\s+device$") { $serials += $Matches[1] }
    }
    return $serials
}

function Build-Apk {
    Push-Location $RootDir
    try {
        & flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed." }
        & flutter build apk --release
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk --release failed." }
    } finally {
        Pop-Location
    }
}

function Start-Emulator {
    param([string]$AvdName, [int]$Port)

    $serial = "emulator-$Port"
    if ((Get-OnlineSerials) -contains $serial) { return }
    Start-Process -FilePath $EmulatorExe `
        -ArgumentList @("-avd", $AvdName, "-port", "$Port", "-read-only", "-no-snapshot", "-no-boot-anim", "-gpu", "host") `
        -RedirectStandardOutput (Join-Path $env:TEMP "gingaf-emu-$Port.log") `
        -RedirectStandardError (Join-Path $env:TEMP "gingaf-emu-$Port.err.log") | Out-Null
    Write-Host "Booting $serial ($AvdName)"
}

function Wait-Boot {
    param([string]$Serial)

    $deadline = (Get-Date).AddSeconds(180)
    while ((Get-Date) -lt $deadline) {
        if ((Get-OnlineSerials) -contains $Serial) {
            $boot = (Invoke-Adb @("-s", $Serial, "shell", "getprop", "sys.boot_completed") 2>$null | Out-String).Trim()
            if ($boot -eq "1") { return }
        }
        Start-Sleep -Seconds 2
    }
    throw "Timed out waiting for $Serial."
}

function Launch-Companion {
    param([string]$Serial, [string]$DeviceClass)

    Invoke-Adb @("-s", $Serial, "shell", "wm", "size", "1920x1080") | Out-Null
    Invoke-Adb @("-s", $Serial, "shell", "settings", "put", "system", "accelerometer_rotation", "0") | Out-Null
    Invoke-Adb @("-s", $Serial, "shell", "settings", "put", "system", "user_rotation", "0") | Out-Null
    Invoke-Adb @("-s", $Serial, "install", "-r", $ApkPath) | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "APK install failed on $Serial." }

    $json = (@{ remoteDevice = $DeviceClass; discoveryUrl = $DiscoveryUrl; testbedMqtt = "mqtt://10.0.2.2:1883" } | ConvertTo-Json -Compress)
    $uri = "data:application/json;base64," + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
    Invoke-Adb @("-s", $Serial, "shell", "am", "force-stop", $AppId) | Out-Null
    Invoke-Adb @("-s", $Serial, "shell", "am start -n $MainActivity --es GINGA_CONFIG '$uri'") | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Launch failed for $DeviceClass on $Serial." }
    Write-Host "Started $DeviceClass on $Serial"
}

switch ($Action) {
    "build" {
        Build-Apk
    }
    "status" {
        Ensure-AdbServer
        Invoke-Adb @("devices")
    }
    "down" {
        Ensure-AdbServer
        foreach ($serial in @($VrSerial, $AccSerial)) {
            if ((Get-OnlineSerials) -contains $serial) {
                Invoke-Adb @("-s", $serial, "emu", "kill") 2>$null | Out-Null
            }
        }
        Invoke-Adb @("kill-server") 2>$null | Out-Null
    }
    "up" {
        if (-not $SkipBuild -or -not (Test-Path $ApkPath)) { Build-Apk }
        Ensure-AdbServer
        $avdName = $Avd
        if (-not $avdName) {
            $avds = @(& $EmulatorExe -list-avds 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
            if ($avds.Count -eq 0) { throw "No Android AVDs found." }
            $avdName = $avds[0]
        }
        Start-Emulator -AvdName $avdName -Port $VrPort
        Start-Emulator -AvdName $avdName -Port $AccPort
        Wait-Boot -Serial $VrSerial
        Wait-Boot -Serial $AccSerial
        Launch-Companion -Serial $VrSerial -DeviceClass "ncl-360-vr"
        Launch-Companion -Serial $AccSerial -DeviceClass "html-accessibility"
    }
}
