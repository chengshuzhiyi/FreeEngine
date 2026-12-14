# SPDX-License-Identifier: GPL-3.0-or-later
param(
    [Parameter(Mandatory)][string]$QtRoot,
    [Parameter(Mandatory)][string]$TargetDir,
    [ValidateSet('Auto','Required','Off')][string]$Mode = 'Auto',
    [string]$Cache = '',
    [string]$Python = 'python'
)
$ErrorActionPreference = 'Stop'
if ($Mode -eq 'Off') { return }
$kit = (Resolve-Path -LiteralPath $QtRoot).Path
$dest = (Resolve-Path -LiteralPath $TargetDir).Path
# Cache is keyed on the kit version so a kit upgrade rebuilds the plugin
if (!$Cache) {
    $kitVersion = Split-Path (Split-Path $kit -Parent) -Leaf
    $Cache = Join-Path ([IO.Path]::GetTempPath()) "fk-webview2-$kitVersion"
}
foreach ($dll in 'Qt6Core.dll', 'Qt6Quick.dll') {
    if ((Get-FileHash "$kit\bin\$dll").Hash -ne (Get-FileHash "$dest\$dll").Hash) {
        throw "Web deployment needs the client's exact Qt kit ($dll)"
    }
}
function Install-WebModule([string]$Name, [string[]]$Libraries) {
    if (!(Test-Path "$kit\qml\$Name\qmldir")) {
        if ($Mode -eq 'Required') { throw "Missing $Name in $kit" }
        Write-Warning "Skipping $Name (not installed)"
        return
    }
    foreach ($lib in $Libraries) { Copy-Item -LiteralPath "$kit\bin\$lib.dll" -Destination $dest }
    [IO.Directory]::CreateDirectory("$dest\qml") | Out-Null
    Copy-Item -LiteralPath "$kit\qml\$Name" -Destination "$dest\qml" -Recurse -Force
}
Install-WebModule QtWebSockets @('Qt6WebSockets')
$native = "$kit\plugins\webview\qtwebview_webview2.dll"
if (Test-Path $native) {
    if (Test-Path "$kit\bin\WebView2Loader.dll") {
        Copy-Item "$kit\bin\WebView2Loader.dll" $dest
    }
} elseif ((Test-Path "$kit\include\QtWebView\6.*") -and (Test-Path "$kit\lib\libQt6Core.a")) {
    # Qt's MinGW package contains the QML frontend only. Match its private ABI.
    $compiler = "$kit\..\..\Tools\mingw1310_64\bin\g++.exe"
    if (!(Test-Path $compiler)) { $compiler = (Get-Command g++.exe).Source }
    & $Python "$PSScriptRoot\webview2\build.py" $kit $Cache --cxx $compiler
    if ($LASTEXITCODE -ne 0) { throw 'WebView2 plugin build failed' }
    $native = "$Cache\qtwebview_webview2.dll"
    Copy-Item "$Cache\WebView2Loader.dll","$Cache\WebView2-LICENSE.txt","$Cache\WebView2-NOTICE.txt" $dest
} else {
    $reason = 'Install qtwebview and its native plugin for the client Qt kit. External browsing is still available.'
    if ($Mode -eq 'Required') { throw $reason }
    Write-Warning $reason
    return
}
[IO.Directory]::CreateDirectory("$dest\webview") | Out-Null
Copy-Item -LiteralPath $native -Destination "$dest\webview"
Install-WebModule QtWebView @('Qt6WebView', 'Qt6WebViewQuick')
