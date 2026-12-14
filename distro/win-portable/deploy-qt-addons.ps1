# SPDX-License-Identifier: GPL-3.0-or-later
# 为已部署的 MinGW 客户端补齐 QML 模块。
#
# 部署内容由客户端本体与所有扩展包里真实的 import 决定，不维护模块清单：
# 扩展包随时可能引入新的 Qt 模块，硬编码清单必然漏装，且漏装只在运行期报
# "module xxx is not installed"。因此这里扫描源码 import → 整目录镜像模块 →
# 再由 windeployqt 补齐模块依赖的 Qt 库与插件 → 最后逐项校验。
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
$exe = Join-Path $dest 'FreeKill.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing $exe" }

function Get-ModulePath([string]$name) { "qml\" + $name.Replace('.', '\') }

# 已有的文件必须与本套 Qt 一致；只补不覆盖，避免破坏正在使用的安装目录
$newFiles = 0
function Copy-Missing([string]$source, [string]$relative) {
    $target = Join-Path $dest $relative
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
            throw "Existing file differs: $target. Use a clean staging directory or the matching SDK."
        }
        return
    }
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
    [IO.File]::Copy($source, $target, $false)
    $script:newFiles++
}


# 1. 从真实的 QML 源码收集 import（跳过 Qt 自带的 qml\ 目录）
#
# 扩展包（dr-* 等）装在玩家机器上，不在本仓库的部署目录里，构建时扫不到，
# 因此额外把 test/qt-addons 当作「扩展所需模块」的声明文件一起扫描。
$probe = Join-Path $PSScriptRoot '..\..\test\qt-addons'
$roots = @($dest)
if (Test-Path -LiteralPath $probe -PathType Container) { $roots += (Resolve-Path -LiteralPath $probe).Path }
$qtDir = "$dest\qml\"
$imports = foreach ($root in $roots) {
    foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -Filter '*.qml' -File) {
        if ($file.FullName.StartsWith($qtDir, [StringComparison]::OrdinalIgnoreCase)) { continue }
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($file.FullName), '(?m)^\s*import\s+(Qt[\w.]*)')) {
            $m.Groups[1].Value
        }
    }
}
$imports = @($imports | Sort-Object -Unique)

# 只处理本套 Qt 里真实存在的 QML 模块；其余由程序自身或其它依赖提供
$modules = @($imports | Where-Object {
    Test-Path -LiteralPath ("$kit\" + (Get-ModulePath $_) + '\qmldir') -PathType Leaf })
foreach ($name in $imports) {
    if ($modules -notcontains $name) {
        Write-Warning "Qt module $name is not installed in $kit; skipped (it must be provided by another dependency)."
    }
}
if (!$modules) { throw "No Qt QML modules found in $dest. Is this a deployed client directory?" }


# 2. 版本校验：MinGW 与 MSVC 套件不能混用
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


# 3. 整目录镜像每个被 import 的模块（含 mesh、qsb、插件等非 QML 数据）
foreach ($module in $modules) {
    $sourceDir = "$kit\" + (Get-ModulePath $module)
    $base = (Get-ModulePath $module) + '\'
    foreach ($file in Get-ChildItem -LiteralPath $sourceDir -Recurse -File) {
        Copy-Missing $file.FullName ($base + $file.FullName.Substring($sourceDir.Length + 1))
    }
}

# 可选格式插件：缺失只告警，不影响模块本身
$extraPlugins = @('assetimporters\assimp.dll', 'imageformats\qwebp.dll')
$plugins = @($extraPlugins | Where-Object { Test-Path -LiteralPath "$kit\plugins\$_" -PathType Leaf })
foreach ($extra in $extraPlugins) {
    if ($plugins -notcontains $extra) {
        Write-Warning "Missing optional plugin plugins\$extra, skipped."
    }
}
$includePlugins = @($plugins | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })


# 4. 让 windeployqt 补齐模块依赖的 Qt 库
$oldPath = $env:Path
try {
    $env:Path = "$kit\bin;$oldPath"
    # 扫描本源（部署目录 + 扩展声明），模块清单交给 Qt 自己解析
    $deployArgs = @('--release', '--dry-run', '--force', '--json', '--no-translations',
        '--no-compiler-runtime')
    foreach ($root in $roots) { $deployArgs += @('--qmldir', $root) }
    # 插件缺失时不能把名字传给 windeployqt，否则它会直接失败
    if ($includePlugins.Count -gt 0) {
        $deployArgs += @('--include-plugins', ($includePlugins -join ','))
    }
    $deployArgs += $exe
    $json = & "$kit\bin\windeployqt.exe" @deployArgs
    if ($LASTEXITCODE -ne 0) { throw "windeployqt failed ($LASTEXITCODE)" }
} finally {
    $env:Path = $oldPath
}
foreach ($entry in ($json -join [Environment]::NewLine | ConvertFrom-Json).files) {
    $src = [IO.Path]::GetFullPath($entry.source)
    if (!$src.StartsWith("$kit\", [StringComparison]::OrdinalIgnoreCase)) { continue }
    $relative = $src.Substring($kit.Length + 1)
    # Qt 运行时库在 SDK 的 bin\ 下，部署后要放在客户端根目录
    if ($relative -match '^bin\\(Qt6[\w]+\.dll)$') { Copy-Missing $src $Matches[1]; continue }
    # 模块目录已在第 3 步整目录拷贝，这里补 windeployqt 报告的其余运行文件
    if ($relative.StartsWith('qml\')) { Copy-Missing $src $relative }
}
foreach ($plugin in $plugins) { Copy-Missing "$kit\plugins\$plugin" "plugins\$plugin" }


# 5. 校验：import 到的模块及其插件必须真的落地
foreach ($module in $modules) {
    $relative = Get-ModulePath $module
    if (!(Test-Path -LiteralPath "$dest\$relative\qmldir" -PathType Leaf)) {
        throw "QML module $module was not deployed to $dest\$relative"
    }
    foreach ($line in Get-Content -LiteralPath "$dest\$relative\qmldir") {
        if ($line -match '^(?:optional )?plugin (\w+)') {
            if (!(Test-Path -LiteralPath "$dest\$relative\$($Matches[1]).dll" -PathType Leaf)) {
                throw "QML module $module is missing plugin $($Matches[1]).dll"
            }
        }
    }
}
Write-Host "[+] Qt add-ons: $newFiles new files, $($modules.Count) modules verified in $dest"
