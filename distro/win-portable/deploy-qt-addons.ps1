# SPDX-License-Identifier: GPL-3.0-or-later
# Install the client-side QML extensions into an already deployed MinGW build.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$QtRoot,
    [Parameter(Mandatory)][string]$TargetDir,
    [ValidateSet('Auto', 'Required', 'Off')][string]$Mode = 'Required'
)
$ErrorActionPreference = 'Stop'
if ($Mode -eq 'Off') { return }
$kit = (Resolve-Path -LiteralPath $QtRoot).Path.TrimEnd('\')
$dest = (Resolve-Path -LiteralPath $TargetDir).Path
$probe = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..\test\qt-addons").Path
$exe = Join-Path $dest 'FreeKill.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing $exe" }

$modules = foreach ($line in Get-Content -LiteralPath "$probe\main.qml") {
    if ($line -match '^import (QtQuick3D[\w.]*|QtQuick\.[\w.]+)\b') {
        'qml\' + $Matches[1].Replace('.', '\')
    }
}
$plugins = @('assetimporters\assimp.dll', 'imageformats\qwebp.dll')
$needs = @($modules | ForEach-Object { "$_\qmldir" }) + @($plugins | ForEach-Object { "plugins\$_" })
$missing = @($needs | Where-Object { !(Test-Path -LiteralPath "$kit\$_" -PathType Leaf) })
if ($missing) {
    $message = "Incomplete Qt SDK ($kit). Install qtquick3d qtquick3dphysics qtquicktimeline qtimageformats. Missing: $($missing -join ', ')"
    if ($Mode -eq 'Auto') { Write-Warning "$message. Skipping Qt add-ons."; return }
    throw $message
}

# Version strings alone do not distinguish the MinGW and MSVC kits.
foreach ($name in 'Qt6Quick.dll', 'Qt6Qml.dll', 'Qt6Gui.dll', 'Qt6ShaderTools.dll') {
    if ((Get-FileHash -LiteralPath "$kit\bin\$name").Hash -ne (Get-FileHash -LiteralPath "$dest\$name").Hash) {
        throw "$name does not match the target. Use the exact Qt kit used to build this client."
    }
}
# windeployqt may patch the install prefix in Qt6Core.dll.
if ((Get-Item -LiteralPath "$kit\bin\Qt6Core.dll").VersionInfo.FileVersion -ne
    (Get-Item -LiteralPath "$dest\Qt6Core.dll").VersionInfo.FileVersion) {
    throw 'Qt6Core.dll version mismatch'
}

# Scan the real import list even if the active core does not use these types yet.
# Ask Qt for its dependency graph without letting it overwrite the existing runtime.
$oldPath = $env:Path
try {
    $env:Path = "$kit\bin;$oldPath"
    $json = & "$kit\bin\windeployqt.exe" --release --dry-run --force --json --no-translations --no-compiler-runtime --qmldir $probe --include-plugins qwebp,assimp $exe
    if ($LASTEXITCODE -ne 0) { throw "windeployqt failed ($LASTEXITCODE)" }
} finally {
    $env:Path = $oldPath
}
$files = @{}
foreach ($entry in ($json -join [Environment]::NewLine | ConvertFrom-Json).files) {
    $src = [IO.Path]::GetFullPath($entry.source)
    if (!$src.StartsWith("$kit\", [StringComparison]::OrdinalIgnoreCase)) { continue }
    $relative = $src.Substring($kit.Length + 1)
    if ($relative -match '^bin\\(Qt6Quick(?:3D|Particles|Timeline|VectorImage)\w*\.dll)$') {
        $files[$Matches[1]] = $src
    } elseif ($relative -match '^qml\\(?:QtQuick3D|QtQuick\\(?:Particles|Timeline|VectorImage))\\') {
        $files[$relative] = $src
    }
}
foreach ($plugin in $plugins) { $files[$plugin] = "$kit\plugins\$plugin" }
# AxisHelper references this mesh by relative URL. windeployqt skips .mesh files.
$grid = 'qml\QtQuick3D\Helpers\meshes\axisGrid.mesh'
if (Test-Path -LiteralPath "$kit\$grid") { $files[$grid] = "$kit\$grid" }
foreach ($module in $modules) {
    $descriptor = "$module\qmldir"
    if (!$files.ContainsKey($descriptor)) { throw "QML scan missed $module" }
    foreach ($line in Get-Content -LiteralPath $files[$descriptor]) {
        if ($line -match '^(?:optional )?plugin (\w+)') {
            $plugin = "$module\$($Matches[1]).dll"
            if (!$files.ContainsKey($plugin)) { throw "QML scan missed $plugin" }
        }
    }
}
foreach ($lib in '3D', '3DAssetImport', '3DAssetUtils', '3DRuntimeRender', '3DPhysics', '3DParticles', '3DHelpers', '3DEffects', 'Timeline', 'VectorImage', 'Particles') {
    if (!$files.ContainsKey("Qt6Quick$lib.dll")) { throw "QML scan missed Qt6Quick$lib.dll" }
}

# Check all collisions before writing. Never replace a file in a live installation.
$pending = foreach ($relative in $files.Keys) {
    $path = Join-Path $dest $relative
    if (!(Test-Path -LiteralPath $path)) { $relative; continue }
    if ((Get-FileHash -LiteralPath $files[$relative]).Hash -ne (Get-FileHash -LiteralPath $path).Hash) {
        throw "Existing file differs: $path. Use a clean staging directory or the matching SDK."
    }
}
foreach ($relative in $pending) {
    $path = Join-Path $dest $relative
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
    [IO.File]::Copy($files[$relative], $path, $false)
}
Write-Host "[+] Qt add-ons: $(@($pending).Count) new files, $($files.Count) total in $dest"
