# SPDX-License-Identifier: GPL-3.0-or-later
# Run FreeKill itself with an isolated working directory, never the player's database.
param(
    [Parameter(Mandatory)][string]$ClientDir,
    [string]$Screenshot,
    [switch]$Preview
)
$ErrorActionPreference = 'Stop'
$client = (Resolve-Path -LiteralPath $ClientDir).Path
$exe = Join-Path $client 'FreeKill.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "No client in $client" }
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$work = Join-Path $tempRoot ("fk-qt-" + [guid]::NewGuid().ToString('N'))
$start = New-Object System.Diagnostics.ProcessStartInfo
$start.FileName = $exe
$start.WorkingDirectory = $work
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
if ($Preview) { $start.Arguments = '--preview' }
foreach ($key in 'QML2_IMPORT_PATH', 'QML_IMPORT_PATH', 'QT_PLUGIN_PATH', 'QT_QPA_PLATFORM_PLUGIN_PATH') {
    $start.EnvironmentVariables.Remove($key)
}
$start.EnvironmentVariables['QML_DISABLE_DISK_CACHE'] = '1'
$start.EnvironmentVariables['QSG_INFO'] = '1'

function Invoke-Scene([string]$Marker) {
    $process = [Diagnostics.Process]::Start($start)
    if ($Preview) { $process.WaitForExit() }
    elseif (!$process.WaitForExit(25000)) {
        $process.Kill()
        $process.WaitForExit()
        throw 'Qt scene timed out'
    }
    $log = Get-Content -LiteralPath "$work\freekill.server.log" -Encoding UTF8
    $ok = $log -match $Marker
    if ($process.ExitCode -ne 0 -or (!$Preview -and !$ok) -or ($log -match '\[(C|E)\]|3D is not functional|Pending resource cleanup queue')) {
        throw "Qt scene failed ($($process.ExitCode)) $($log -join [Environment]::NewLine)"
    }
    $log
}

try {
    foreach ($sub in 'Fk', 'packages', 'image') {
        [IO.Directory]::CreateDirectory("$work\$sub") | Out-Null
    }
    foreach ($file in 'main.qml', 'crystal.gltf', 'moon.svg', 'glow.webp') {
        Copy-Item -LiteralPath "$PSScriptRoot\$file" -Destination "$work\Fk"
    }
    $sql = "$client\packages\init.sql"
    if (!(Test-Path -LiteralPath $sql)) { $sql = "$PSScriptRoot\..\..\packages\init.sql" }
    Copy-Item -LiteralPath $sql -Destination "$work\packages"
    if (Test-Path -LiteralPath "$client\image\icon.png") {
        Copy-Item -LiteralPath "$client\image\icon.png" -Destination "$work\image"
    }
    $log = Invoke-Scene 'FK_QT_ADDONS_OK'
    if ($Preview) { return }
    # A successful RuntimeLoader alone does not guarantee that View3D rendered.
    Add-Type -AssemblyName System.Drawing
    $image = [System.Drawing.Bitmap]::FromFile("$work\scene.png")
    try {
        $cyan = 0
        for ($x = 42; $x -le 58; $x++) {
            for ($y = 30; $y -le 50; $y++) {
                $p = $image.GetPixel([int]($image.Width * $x / 100), [int]($image.Height * $y / 100))
                if ($p.G -gt 65 -and $p.B -gt 85 -and $p.B -gt $p.R + 50) { $cyan++ }
            }
        }
        if ($cyan -lt 60) { throw "No rendered crystal in the center of the scene ($cyan pixels)" }
    } finally {
        $image.Dispose()
    }
    if ($Screenshot) { Copy-Item -LiteralPath "$work\scene.png" -Destination $Screenshot }
    $log -match 'Creating QRhi|using this adapter|FK_QT_ADDONS_OK|\[W\]'
    Write-Host "[+] Render check passed ($cyan samples)"

    # Switching from a 3D board to 2D unloads the last View3D before Qt.quit().
    # Keep the original test above as it also covers exit with a live 3D scene.
    Set-Content -LiteralPath "$work\Fk\main.qml" -Encoding Ascii -Value @'
import QtQuick
import QtQuick3D
Window {
    visible: true
    width: 320
    height: 200
    opacity: 0.005
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    Loader {
        id: scene
        anchors.fill: parent
        sourceComponent: View3D {
            PerspectiveCamera { z: 400 }
            DirectionalLight {}
            Model { source: "#Cube"; materials: PrincipledMaterial {} }
        }
    }
    Timer {
        interval: 700
        running: true
        onTriggered: {
            if (scene.status !== Loader.Ready) return
            scene.active = false
            finish.start()
        }
    }
    Timer {
        id: finish
        interval: 150
        onTriggered: {
            if (!scene.item) console.log("FK_QT_UNLOADED")
            Qt.quit()
        }
    }
}
'@
    $null = Invoke-Scene 'FK_QT_UNLOADED'
    Write-Host '[+] View3D unload check passed'
} finally {
    if ((Test-Path -LiteralPath $work) -and [IO.Path]::GetDirectoryName((Resolve-Path -LiteralPath $work).Path) -eq $tempRoot.TrimEnd('\')) {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
