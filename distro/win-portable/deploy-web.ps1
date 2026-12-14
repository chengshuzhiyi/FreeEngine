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
# The installation folder can have any name. Use the actual kit and allow
# windeployqt to patch the Qt6Core install prefix in the deployed copy.
$kitVersion = ([version](Get-Item -LiteralPath "$kit\bin\Qt6Core.dll").VersionInfo.FileVersion).ToString(3)
if ($kitVersion -ne '6.11.3' -or
    ([version](Get-Item -LiteralPath "$dest\Qt6Core.dll").VersionInfo.FileVersion).ToString(3) -ne $kitVersion -or
    (Get-FileHash -LiteralPath "$kit\bin\Qt6Quick.dll").Hash -ne (Get-FileHash -LiteralPath "$dest\Qt6Quick.dll").Hash) {
    throw "Web deployment requires the client's exact Qt 6.11.3 kit"
}

function Install-WebModule([string]$Name, [string[]]$Libraries) {
    if (!(Test-Path -LiteralPath "$kit\qml\$Name\qmldir")) {
        if ($Mode -eq 'Required') { throw "Missing $Name in $kit" }
        Write-Warning "Skipping $Name (not installed)"
        return
    }
    foreach ($lib in $Libraries) {
        $dll = Get-Item -LiteralPath "$kit\bin\$lib.dll"
        if (([version]$dll.VersionInfo.FileVersion).ToString(3) -ne $kitVersion) { throw "Wrong Qt version: $lib" }
        Copy-Item -LiteralPath $dll.FullName -Destination $dest
    }
    [IO.Directory]::CreateDirectory("$dest\qml") | Out-Null
    Copy-Item -LiteralPath "$kit\qml\$Name" -Destination "$dest\qml" -Recurse -Force
}

Install-WebModule QtWebSockets @('Qt6WebSockets')
$native = "$kit\plugins\webview\qtwebview_webview2.dll"
$temporary = $null
try {
    if (Test-Path -LiteralPath $native) {
        if (Test-Path -LiteralPath "$kit\bin\WebView2Loader.dll") {
            Copy-Item -LiteralPath "$kit\bin\WebView2Loader.dll" -Destination $dest
        }
    } elseif ((Test-Path -LiteralPath "$kit\include\QtWebView\$kitVersion") -and
              (Test-Path -LiteralPath "$kit\lib\libQt6Core.a")) {
        # The official MinGW kit contains only the QML frontend.
        if (!$Cache) {
            $temporary = Join-Path ([IO.Path]::GetTempPath()) ("fk-webview2-$kitVersion-" + [guid]::NewGuid().ToString('N'))
            $Cache = $temporary
        }
        try {
            $compiler = "$kit\..\..\Tools\mingw1310_64\bin\g++.exe"
            if ($env:MINGW_ROOT) { $compiler = "$env:MINGW_ROOT\bin\g++.exe" }
            if (!(Test-Path -LiteralPath $compiler)) { $compiler = (Get-Command g++.exe).Source }
            & $Python "$PSScriptRoot\webview2\build.py" $kit $Cache --cxx $compiler --qt-version $kitVersion
            if ($LASTEXITCODE -ne 0) { throw "WebView2 plugin build failed ($LASTEXITCODE)" }
        } catch {
            if ($Mode -eq 'Required') { throw }
            Write-Warning "$($_.Exception.Message). External browsing is still available."
            return
        }
        $native = "$Cache\qtwebview_webview2.dll"
        Copy-Item -LiteralPath "$Cache\WebView2Loader.dll","$Cache\WebView2-LICENSE.txt","$Cache\WebView2-NOTICE.txt" -Destination $dest
    } else {
        $reason = 'Install qtwebview and its native plugin for the client Qt kit. External browsing is still available.'
        if ($Mode -eq 'Required') { throw $reason }
        Write-Warning $reason
        return
    }
    [IO.Directory]::CreateDirectory("$dest\webview") | Out-Null
    Copy-Item -LiteralPath $native -Destination "$dest\webview"
    Install-WebModule QtWebView @('Qt6WebView', 'Qt6WebViewQuick')
} finally {
    if ($temporary -and (Test-Path -LiteralPath $temporary) -and
        (Resolve-Path -LiteralPath $temporary).Path -eq $temporary -and
        [IO.Path]::GetDirectoryName($temporary) -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $temporary -Recurse -Force
    }
}
