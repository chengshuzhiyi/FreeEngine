# SPDX-License-Identifier: GPL-3.0-or-later
# Deploy the Windows QML extensions or verify a staged release and its archives.
[CmdletBinding(DefaultParameterSetName='Deploy')]
param(
    [Parameter(Mandatory, ParameterSetName='Deploy')][string]$QtRoot,
    [Parameter(Mandatory, ParameterSetName='Deploy')]
    [Parameter(Mandatory, ParameterSetName='Verify')][string]$TargetDir,
    [Parameter(Mandatory, ParameterSetName='Install')][string]$InstallSdk,
    [Parameter(ParameterSetName='Deploy')][ValidateSet('Auto', 'Required', 'Off')][string]$Mode = 'Required',
    [Parameter(Mandatory, ParameterSetName='Verify')][switch]$Verify,
    [Parameter(ParameterSetName='Verify')][string[]]$Archive,
    [string]$SevenZip
)
$ErrorActionPreference = 'Stop'
if ($Mode -eq 'Off') { return }
function Assert-QtVersion([string]$Path) {
    $version = (Get-Item -LiteralPath $Path).VersionInfo
    $actual = "$($version.FileMajorPart).$($version.FileMinorPart).$($version.FileBuildPart)"
    if ($actual -ne '6.11.3') { throw "Windows requires Qt 6.11.3. Found $actual in $Path" }
}

# The Qt 6.11.3 Windows repository is split by compiler. Both the clean CI
# installation and the offline-kit repair use the same SHA-256 pins.
$qtHashes = [ordered]@{
    qtbase               = '643531b7858fd8e0b4cd1ffe65bd5c134c4f6d246803c80a09c80e28796a6c83'
    qtsvg                = 'f9c7f9d1032b3a19a1f717608d26a46973dd2821f82a7af39574169d7f204fdf'
    qtdeclarative        = '1e50df78b08286d0e69cceca484e610e961340153a36677f1f694291b1655fe1'
    qttools              = '3298a02a2e58172e3ea2dd29f5ca326076d0a2b72140896ff5ea357ee8cb65e4'
    qttranslations       = '4f3a3dce75b0df9a941ac34753cb23db659008079f2e183f896f50407b1829d1'
    MinGW                = '69aba981b4db14866eef295a0c1c1756a67c2e68f2353cf8c2ac4498f9b87782'
    d3dcompiler_47       = '9bb91388f28f9a5064c284647d4df18c2ba75e32cd3d1fe7a82750e35c0e3dd8'
    opengl32sw           = '942c6d9a657605645fb6349e59c26145f66934a57423c94216ae92a149d54a51'
    qt5compat            = 'ae19d3a89ab58558379339c6bfff2556bdd663b87b8bed1a7b67a8aa3b7649fa'
    qtmultimedia         = 'cec971fabc4f713addb9930797158b4183766ae68f2781ce991b209c4a6bac42'
    qtshadertools        = '13e2b96e97ec26acc92fa39372140cb16cf8d1882cae15b8c381480637359321'
    qtwebsockets         = 'f0f1fa6687a672e87a4a73d8eda351605ec9645348aabb97ef83630b73c13c4e'
    qtwebview            = '3387aa3142dc8118c04a00bdd24e0ee64fbf21ae110a73e489118491f63947f0'
    qtquick3d            = '5dda69feb608c681eab844a35b9691ee7d2587b31ce00d2c1b7bbc0acf7022dd'
    qtquick3dphysics     = '871b1c9b24b23cd8636c0d6d2e32681040224900b7021f50af803ec550a2808d'
    qtquicktimeline      = '4a3ac8c84430303e69e43988d948502a827a0163dcf46ded75a6845de1c9761d'
    qtimageformats       = 'ebc917b671acb4850bb794f6519f979dbf5d86ed71fb5806a95ec267f6775329'
    tools_mingw1310      = 'a7b502294a903b64fccd4a41ba39f48d3f6c9a5ece167f0cfaeac920d15b344f'
    tools_opensslv3_x64  = 'c0185c2be6b23b53568dbc70a8ea33f1f27e5cd4afa0f5ada57a3b829f55acb8'
}
function Expand-QtPackage([string]$Package, [string]$Destination, [switch]$RuntimeOnly) {
    $repo = 'https://download.qt.io/online/qtsdkrepository/windows_x86/desktop'
    $base = "$repo/qt6_6113/qt6_6113_mingw"
    $build = '6.11.3-0-202610220312'
    $file = "$Package-Windows-Windows_11_24H2-Mingw-Windows-Windows_11_24H2-X86_64.7z"
    $component = 'qt.qt6.6113.win64_mingw'
    $url = $null
    switch ($Package) {
        'tools_mingw1310' {
            $url = "$repo/tools_mingw1310/qt.tools.win64_mingw1310/13.1.0-202407240918mingw1310.7z"
        }
        'tools_opensslv3_x64' {
            $url = "$repo/tools_opensslv3_x64/qt.tools.opensslv3.win_x64/3.0.16-1openssl_3.0.16_prebuild_x64.7z"
        }
        'MinGW' { $file = 'MinGW-w64-x86_64-13.1.0-release-posix-seh-msvcrt-rt_v11-rev1-runtime.7z' }
        'd3dcompiler_47' { $file = 'd3dcompiler_47-x64.7z' }
        'opengl32sw' { $file = 'opengl32sw-64-mesa_11_2_2-signed_sha256.7z' }
        default {
            if ($Package -notin 'qtbase','qtsvg','qtdeclarative','qttools','qttranslations') {
                $component = "qt.qt6.6113.addons.$Package.win64_mingw"
            }
        }
    }
    if (!$url) { $url = "$base/$component/$build$file" }
    $archivePath = Join-Path ([IO.Path]::GetTempPath()) ("fk-$Package-" + [guid]::NewGuid().ToString('N') + '.7z')
    $ProgressPreference = 'SilentlyContinue'
    try {
        Write-Host "[*] Fetching $Package for Qt 6.11.3"
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            try {
                Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $archivePath -TimeoutSec 600
                break
            } catch {
                if ($attempt -eq 3) { throw }
            }
        }
        if ((Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash -ne $qtHashes[$Package]) {
            throw "Qt archive checksum mismatch: $Package"
        }
        $paths = @()
        if ($RuntimeOnly) { $paths = @('bin','modules','plugins','qml') }
        & $SevenZip x -y "-o$Destination" $archivePath @paths | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Failed to extract $Package" }
    } finally {
        if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath }
    }
}

if ($InstallSdk) {
    if (!$SevenZip) { $SevenZip = '7z' }
    $prefix = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallSdk)
    if (Test-Path -LiteralPath $prefix) { throw "Choose a new SDK directory: $prefix" }
    $kit = Join-Path $prefix '6.11.3\mingw_64'
    [IO.Directory]::CreateDirectory($kit) | Out-Null
    foreach ($package in $qtHashes.Keys) {
        $target = switch ($package) {
            'tools_mingw1310' { $prefix }
            'tools_opensslv3_x64' { "$prefix\Tools\OpenSSLv3" }
            { $_ -in 'MinGW','d3dcompiler_47','opengl32sw' } { "$kit\bin" }
            default { $kit }
        }
        Expand-QtPackage $package $target
    }
    Set-Content -LiteralPath "$kit\bin\qt.conf" -Encoding Ascii -Value '[Paths]', 'Prefix=..'
    Assert-QtVersion "$kit\bin\Qt6Core.dll"
    return
}

$dest = (Resolve-Path -LiteralPath $TargetDir).Path.TrimEnd('\')
$exe = Join-Path $dest 'FreeKill.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing $exe" }

Assert-QtVersion "$dest\Qt6Core.dll"

# Minimum runtime contract of test/qt-addons. Additional modules are discovered
# from the real client and packages, not restricted to this list.
$libraries = @('3D', '3DUtils', '3DAssetImport', '3DAssetUtils', '3DRuntimeRender', '3DPhysics',
               '3DParticles', '3DHelpers', '3DHelpersImpl', '3DEffects', 'Timeline', 'VectorImage', 'Particles')
$grid = 'qml\QtQuick3D\Helpers\meshes\axisGrid.mesh'
$probe = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..\test\qt-addons").Path
function Get-QmlModuleFiles([string]$Base, [string[]]$Modules) {
    foreach ($module in $Modules) {
        $descriptor = "$module\qmldir"
        $descriptor
        if (!(Test-Path -LiteralPath "$Base\$descriptor" -PathType Leaf)) { continue }
        foreach ($line in Get-Content -LiteralPath "$Base\$descriptor") {
            if ($line -match '^(?:optional )?plugin (\w+)') { "$module\$($Matches[1]).dll" }
        }
    }
}
if ($Verify) {
    # Verification also runs without an SDK. Check all declared probe modules
    # and their plugins even when the entire directory is absent from staging.
    $probeModules = @('qml\QtQuick3D', 'qml\QtQuick3D\Helpers', 'qml\QtQuick3D\Helpers\impl')
    foreach ($line in Get-Content -LiteralPath "$probe\main.qml") {
        if ($line -match '^\s*import\s+(Qt[\w.]*)\b') { $probeModules += 'qml\' + $Matches[1].Replace('.', '\') }
    }
    $required = @(
        'Qt6Quick.dll', 'Qt6Qml.dll', 'Qt6Gui.dll', 'Qt6ShaderTools.dll',
        'qml\QtQuick3D\qquick3dplugin.dll', 'qml\QtQuick3D\Helpers\qtquick3dhelpersplugin.dll',
        'qml\QtQuick3D\Helpers\impl\qtquick3dhelpersimplplugin.dll',
        'qml\QtQuick3D\Helpers\OrbitCameraController.qml', $grid,
        'assetimporters\assimp.dll', 'imageformats\qwebp.dll'
    )
    $required += $libraries | ForEach-Object { "Qt6Quick$_.dll" }
    $required += Get-QmlModuleFiles $dest ($probeModules | Sort-Object -Unique)
    foreach ($relative in $required) {
        $file = Join-Path $dest $relative
        if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Item -LiteralPath $file).Length -eq 0) {
            throw "Missing or empty Qt Quick 3D file: $file"
        }
        # The third-party Assimp binary has no Windows version resource.
        if ($relative -like 'Qt6*.dll' -or $relative -like 'qml\*.dll') { Assert-QtVersion $file }
    }
    if (!$Archive) { return }
    if (!$SevenZip) { $SevenZip = '7z' }

    # Verify the runtime actually shipped to users, including the update ZIP.
    $expected = @{}
    $files = @(Get-ChildItem -LiteralPath $dest -Filter '*.dll' -File)
    $files += Get-Item -LiteralPath $exe
    foreach ($dir in 'qml', 'assetimporters', 'imageformats', 'platforms', 'webview') {
        if (Test-Path -LiteralPath "$dest\$dir") { $files += Get-ChildItem -LiteralPath "$dest\$dir" -Recurse -File }
    }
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
            if ($line -match '^Path = (.+)$') {
                $member = $Matches[1].Replace('/', '\')
                if ($member -match '\.db(?:-wal|-shm|-journal|\.lock)?$') {
                    throw "Unexpected player database in $path - $member"
                }
            }
            if ($line -match '^Size = (\d+)$') { $sizes[$member] = [long]$Matches[1] }
        }
        foreach ($name in $expected.Keys) {
            if ($sizes[$name] -ne $expected[$name]) {
                throw "Missing or truncated runtime file in $path - $name"
            }
        }
        & $SevenZip t $path | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Archive integrity check failed: $path" }
        Write-Host "[+] Qt Quick 3D verified in $path"
    }
    return
}

# This fallback is restricted to the upstream Qt 6.11.3 MinGW x64 kit.
# Work on a private copy so builds never install into the host's Qt directory.
function Deploy-WithQtModules([string[]]$MissingFiles) {
    $packages = foreach ($file in $MissingFiles) {
        switch -Regex ($file) {
            'Physics'           { 'qtquick3dphysics'; break }
            'Quick3D|assimp'    { 'qtquick3d'; break }
            'Timeline'          { 'qtquicktimeline'; break }
            'qwebp'             { 'qtimageformats'; break }
            default             { throw "Incomplete base Qt SDK: $file" }
        }
    }
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $staging = Join-Path $temp ('fk-qt-sdk-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.Directory]::CreateDirectory($staging) | Out-Null
        foreach ($dir in 'bin', 'mkspecs', 'modules', 'plugins', 'qml') {
            Copy-Item -LiteralPath "$kit\$dir" -Destination $staging -Recurse
        }
        if (Test-Path -LiteralPath "$kit\translations\catalogs.json") {
            [IO.Directory]::CreateDirectory("$staging\translations") | Out-Null
            Copy-Item -LiteralPath "$kit\translations\catalogs.json" -Destination "$staging\translations"
        }
        Set-Content -LiteralPath "$staging\bin\qt.conf" -Encoding Ascii -Value '[Paths]', 'Prefix=..'
        foreach ($package in ($packages | Sort-Object -Unique)) {
            Expand-QtPackage $package $staging -RuntimeOnly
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
Assert-QtVersion "$kit\bin\Qt6Core.dll"
Assert-QtVersion "$kit\bin\windeployqt.exe"
# Qt can patch the install prefix in the staged Qt6Core.dll. Compare its
# version and use the unpatched libraries to distinguish MinGW from MSVC.
foreach ($name in 'Qt6Quick.dll', 'Qt6Qml.dll', 'Qt6Gui.dll', 'Qt6ShaderTools.dll') {
    if ((Get-FileHash -LiteralPath "$kit\bin\$name").Hash -ne (Get-FileHash -LiteralPath "$dest\$name").Hash) {
        throw "$name does not match the target. Use the exact Qt kit used to build this client."
    }
}

# Ask Qt to parse the application and packages, including root-level QML.
# Do not mistake modules already installed under qml\ for application imports.
# The probe declares extensions used by packages installed after publication.
$scanArgs = @('-rootPath', $probe)
foreach ($dir in Get-ChildItem -LiteralPath $dest -Directory) {
    if ($dir.Name -notin 'qml', '.git') { $scanArgs += @('-rootPath', $dir.FullName) }
}
$rootFiles = @(Get-ChildItem -LiteralPath $dest -Filter '*.qml' -File)
if ($rootFiles) { $scanArgs += '-qmlFiles'; $scanArgs += $rootFiles.FullName }
$importsJson = & "$kit\bin\qmlimportscanner.exe" @scanArgs
if ($LASTEXITCODE -ne 0) { throw "qmlimportscanner failed ($LASTEXITCODE)" }
$imports = ($importsJson -join [Environment]::NewLine | ConvertFrom-Json) |
    Where-Object { $_.type -eq 'module' -and $_.name -match '^Qt[\w.]*$' } |
    Select-Object -ExpandProperty name -Unique
if ($imports -notcontains 'QtQuick3D.Helpers') { throw "Missing Qt Quick 3D probe in $probe" }

$modules = foreach ($name in $imports) {
    $module = 'qml\' + $name.Replace('.', '\')
    # The web surface is loaded on demand, with its own Auto/Required policy.
    if ($name -in 'QtWebView', 'QtWebSockets' -and !(Test-Path -LiteralPath "$kit\$module\qmldir")) { continue }
    $module
}
$modules += 'qml\QtQuick3D\Helpers\impl'
$plugins = @('assetimporters\assimp.dll', 'imageformats\qwebp.dll')
$needs = @($plugins | ForEach-Object { "plugins\$_" })
$needs += $libraries | ForEach-Object { "bin\Qt6Quick$_.dll" }
$needs += Get-QmlModuleFiles $kit $modules
$needs += $grid
$missing = @($needs | Where-Object { !(Test-Path -LiteralPath "$kit\$_" -PathType Leaf) })
if ($missing) {
    $message = "Incomplete Qt 6.11.3 SDK ($kit). Missing: $($missing -join ', ')"
    if ($Mode -eq 'Auto') { Write-Warning "$message. Skipping Qt add-ons."; return }
    if (!$SevenZip -or (Get-FileHash -LiteralPath "$kit\bin\Qt6Quick.dll").Hash -ne
        '2fb1caba5902db20b6b70419197291f806df48928737dca5124f0606b8e20c7d') {
        throw $message
    }
    Deploy-WithQtModules $missing
    return
}

# Resolve transitive dependencies with Qt. Only feed the imports above to the
# second scan so Qt's own QML examples and unused optional modules stay out.
$temp = [IO.Path]::GetTempPath()
$scanDir = Join-Path $temp ('fk-qml-' + [guid]::NewGuid().ToString('N'))
$oldPath = $env:Path
try {
    $env:Path = "$kit\bin;$oldPath"
    [IO.Directory]::CreateDirectory($scanDir) | Out-Null
    $imports | ForEach-Object { "import $_" } | Set-Content -LiteralPath "$scanDir\main.qml" -Encoding Ascii
    Add-Content -LiteralPath "$scanDir\main.qml" -Encoding Ascii -Value 'Item {}'
    $argsQt = @('--release', '--dry-run', '--force', '--json', '--no-translations',
                '--no-compiler-runtime', '--qmldir', $scanDir, '--include-plugins', 'qwebp,assimp', $exe)
    $json = & "$kit\bin\windeployqt.exe" @argsQt
    if ($LASTEXITCODE -ne 0) { throw "windeployqt failed ($LASTEXITCODE)" }
} finally {
    $env:Path = $oldPath
    if (Test-Path -LiteralPath "$scanDir\main.qml") { Remove-Item -LiteralPath "$scanDir\main.qml" }
    if (Test-Path -LiteralPath $scanDir) { [IO.Directory]::Delete($scanDir) }
}

$files = @{}
foreach ($entry in ($json -join [Environment]::NewLine | ConvertFrom-Json).files) {
    $src = [IO.Path]::GetFullPath($entry.source)
    if (!$src.StartsWith("$kit\", [StringComparison]::OrdinalIgnoreCase)) { continue }
    $relative = $src.Substring($kit.Length + 1)
    if ($relative -match '^bin\\([^\\]+\.dll)$') {
        if ($Matches[1] -ne 'Qt6Core.dll') { $files[$Matches[1]] = $src }
    } elseif ($relative -match '^plugins\\(.+\.dll)$') {
        # The portable application looks for plugin categories next to FreeKill.exe.
        $files[$Matches[1]] = $src
    } elseif ($relative.StartsWith('qml\')) {
        $files[$relative] = $src
    }
}
# windeployqt omits files such as Helpers/meshes/axisGrid.mesh. Bring in
# module-local runtime assets, without mirroring unrelated child modules.
function Add-QmlAssets([string]$Directory) {
    foreach ($item in Get-ChildItem -LiteralPath $Directory) {
        if ($item.PSIsContainer) {
            if ($item.Name -eq 'designer' -or $item.Name -like 'objects-*') { continue }
            if (!(Test-Path -LiteralPath "$($item.FullName)\qmldir")) { Add-QmlAssets $item.FullName }
        } elseif ($item.Extension -notin '.dll', '.pdb', '.a', '.prl', '.obj', '.metainfo') {
            $files[$item.FullName.Substring($kit.Length + 1)] = $item.FullName
        }
    }
}
foreach ($descriptor in @($files.Keys | Where-Object { $_ -like 'qml\*\qmldir' })) {
    Add-QmlAssets ([IO.Path]::GetDirectoryName($files[$descriptor]))
}
foreach ($need in $needs) {
    $relative = $need -replace '^(bin|plugins)\\', ''
    if (!$files.ContainsKey($relative)) { throw "QML scan missed $relative" }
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
