# SPDX-License-Identifier: GPL-3.0-or-later
# Deploy the Windows QML extensions or verify a staged release and its archives.
[CmdletBinding(DefaultParameterSetName='Deploy')]
param(
    [Parameter(Mandatory, ParameterSetName='Deploy')][string]$QtRoot,
    [Parameter(Mandatory)][string]$TargetDir,
    [Parameter(ParameterSetName='Deploy')][ValidateSet('Auto', 'Required', 'Off')][string]$Mode = 'Required',
    [Parameter(Mandatory, ParameterSetName='Verify')][switch]$Verify,
    [Parameter(ParameterSetName='Verify')][string[]]$Archive,
    [string]$SevenZip
)
$ErrorActionPreference = 'Stop'
if ($Mode -eq 'Off') { return }
$dest = (Resolve-Path -LiteralPath $TargetDir).Path.TrimEnd('\')
$exe = Join-Path $dest 'FreeKill.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing $exe" }

if ($Verify) {
    # Qt6Quick3DUtils alone is also installed by a plain 2D client.
    $required = @(
        'Qt6Quick3D.dll', 'Qt6Quick3DUtils.dll', 'Qt6Quick3DRuntimeRender.dll', 'Qt6Quick3DAssetImport.dll',
        'Qt6Quick3DHelpers.dll', 'qml\QtQuick3D\qmldir', 'qml\QtQuick3D\qquick3dplugin.dll',
        'qml\QtQuick3D\Helpers\qmldir', 'qml\QtQuick3D\Helpers\qtquick3dhelpersplugin.dll',
        'qml\QtQuick3D\Helpers\OrbitCameraController.qml'
    )
    $helpers = "$dest\qml\QtQuick3D\Helpers\qmldir"
    if ((Test-Path -LiteralPath $helpers) -and
        (Select-String -LiteralPath $helpers -Pattern '^depends QtQuick3D\.Helpers\.impl\b' -Quiet)) {
        $required += 'Qt6Quick3DHelpersImpl.dll', 'qml\QtQuick3D\Helpers\impl\qmldir',
                     'qml\QtQuick3D\Helpers\impl\qtquick3dhelpersimplplugin.dll'
    }
    foreach ($relative in $required) {
        $file = Join-Path $dest $relative
        if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Item -LiteralPath $file).Length -eq 0) {
            throw "Missing or empty Qt Quick 3D file: $file"
        }
    }
    if (!$Archive) { return }
    if (!$SevenZip) { $SevenZip = '7z' }

    # Include the complete set of deployed Quick 3D assets in the archive checks.
    $expected = @{}
    $files = @(Get-ChildItem -LiteralPath $dest -Filter 'Qt6Quick3D*.dll' -File)
    $files += Get-ChildItem -LiteralPath "$dest\qml\QtQuick3D" -Recurse -File
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($dest.Length + 1)
        $expected["FreeKill-release\$relative"] = $file.Length
    }

    foreach ($path in $Archive) {
        # 7z exits successfully even when a requested member is absent. Compare the
        # actual paths and lengths, including the archive root used by the updater.
        $listing = & $SevenZip l -ba -slt $path
        if ($LASTEXITCODE -ne 0) { throw "Cannot list $path" }
        $sizes = @{}
        foreach ($line in $listing) {
            if ($line -match '^Path = (.+)$') { $member = $Matches[1].Replace('/', '\') }
            if ($line -match '^Size = (\d+)$') { $sizes[$member] = [long]$Matches[1] }
        }
        foreach ($name in $expected.Keys) {
            if ($sizes[$name] -ne $expected[$name]) {
                throw "Missing or truncated Qt Quick 3D file in $path - $name"
            }
        }
        & $SevenZip t $path | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Archive integrity check failed: $path" }
        Write-Host "[+] Qt Quick 3D verified in $path"
    }
    return
}

# This fallback is restricted to the upstream Qt 6.11.0 MinGW x64 kit.
# Work on a private copy so builds never install into the host's Qt directory.
function Deploy-WithQtModules([string[]]$MissingFiles) {
    $hashes = @{
        qtquick3d        = '4c205451bf2471607627198ab2d1e08e01c9ca4f061c9ab9119143b2f5ae7a60'
        qtquick3dphysics = '7c925ec39eb8707dd8f737c74b218605b5a5e2e8d718f3107fcef7058beb00c4'
        qtquicktimeline  = '4b254310457a1743310b6594cf8c041492f866c2325371f8fcae09cfd3fa358f'
        qtimageformats   = '8100786e9571771c6ddf9d83a44c1ea9011fd9956652891551aea82a6977ea81'
    }
    $packages = foreach ($file in $MissingFiles) {
        switch -Regex ($file) {
            'Physics'           { 'qtquick3dphysics'; break }
            'Quick3D|assimp'    { 'qtquick3d'; break }
            'Timeline'          { 'qtquicktimeline'; break }
            'qwebp'             { 'qtimageformats'; break }
            default             { throw "Incomplete base Qt SDK: $file" }
        }
    }
    $base = 'https://download.qt.io/online/qtsdkrepository/windows_x86/desktop/qt6_6110/qt6_6110_mingw'
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $staging = Join-Path $temp ('fk-qt-sdk-' + [guid]::NewGuid().ToString('N'))
    $ProgressPreference = 'SilentlyContinue'
    try {
        [IO.Directory]::CreateDirectory($staging) | Out-Null
        foreach ($dir in 'bin', 'mkspecs', 'modules', 'plugins', 'qml') {
            Copy-Item -LiteralPath "$kit\$dir" -Destination $staging -Recurse
        }
        Set-Content -LiteralPath "$staging\bin\qt.conf" -Encoding Ascii -Value '[Paths]', 'Prefix=..'
        foreach ($package in ($packages | Sort-Object -Unique)) {
            $name = "6.11.0-0-202603180535$package-Windows-Windows_11_24H2-Mingw-Windows-Windows_11_24H2-X86_64.7z"
            $url = "$base/qt.qt6.6110.addons.$package.win64_mingw/$name"
            $archivePath = Join-Path $staging "$package.7z"
            Write-Host "[*] Fetching Qt 6.11.0 $package for this build"
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $archivePath -TimeoutSec 600
            if ((Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash -ne $hashes[$package]) {
                throw "Qt archive checksum mismatch: $package"
            }
            & $SevenZip x -y "-o$staging" $archivePath bin modules plugins qml | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "Failed to extract $package" }
        }
        # Reuse the same scan, ABI checks and collision checks. No recursive fetch.
        & $PSCommandPath -QtRoot $staging -TargetDir $dest -Mode Required
    } finally {
        if ((Test-Path -LiteralPath $staging) -and (Resolve-Path -LiteralPath $staging).Path -eq $staging -and
            [IO.Path]::GetDirectoryName($staging) -eq $temp) {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
    }
}

$kit = (Resolve-Path -LiteralPath $QtRoot).Path.TrimEnd('\')
$probe = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..\test\qt-addons").Path
$modules = foreach ($line in Get-Content -LiteralPath "$probe\main.qml") {
    if ($line -match '^import (QtQuick3D[\w.]*|QtQuick\.[\w.]+)\b') {
        'qml\' + $Matches[1].Replace('.', '\')
    }
}
$libraries = @('3D', '3DUtils', '3DAssetImport', '3DAssetUtils', '3DRuntimeRender', '3DPhysics',
               '3DParticles', '3DHelpers', '3DEffects', 'Timeline', 'VectorImage', 'Particles')
$helpers = "$kit\qml\QtQuick3D\Helpers\qmldir"
if ((Test-Path -LiteralPath $helpers) -and
    (Select-String -LiteralPath $helpers -Pattern '^depends QtQuick3D\.Helpers\.impl\b' -Quiet)) {
    $modules += 'qml\QtQuick3D\Helpers\impl'
    $libraries += '3DHelpersImpl'
}
$plugins = @('assetimporters\assimp.dll', 'imageformats\qwebp.dll')
$needs = @($modules | ForEach-Object { "$_\qmldir" }) + @($plugins | ForEach-Object { "plugins\$_" })
$needs += $libraries | ForEach-Object { "bin\Qt6Quick$_.dll" }
$missing = @($needs | Where-Object { !(Test-Path -LiteralPath "$kit\$_" -PathType Leaf) })
if ($missing) {
    $message = "Incomplete Qt SDK ($kit). Install qtquick3d qtquick3dphysics qtquicktimeline qtimageformats. Missing: $($missing -join ', ')"
    if ($Mode -eq 'Auto') { Write-Warning "$message. Skipping Qt add-ons."; return }
    if (!$SevenZip -or (Get-FileHash -LiteralPath "$kit\bin\Qt6Quick.dll").Hash -ne
        '15E6CDEAF49F92E3D5180FE3B3CF67E2C71370C494FC75D8EF9175E7AA5EC013') {
        throw $message
    }
    Deploy-WithQtModules $missing
    return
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
foreach ($lib in $libraries) {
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
