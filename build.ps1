# ============================================================
#  FreeKill 一键编译 & 部署脚本
#  用法: .\build.ps1 [-Clean] [-NoDeploy] [-ServerOnly] [-Run]
# ============================================================
param(
    [ValidateSet('Auto', 'Required', 'Off')][string]$QtAddons = 'Auto',
    [switch]$Clean,        # 清理后重新编译
    [switch]$NoDeploy,     # 仅编译，不部署 DLL
    [switch]$ServerOnly,   # 编译纯服务器版（无 GUI）
    [switch]$Run           # 编译完成后直接运行
)

$ErrorActionPreference = "Stop"
$ScriptDir = $PSScriptRoot
$BuildDir  = Join-Path $ScriptDir "build"
$IncludeDir = Join-Path $ScriptDir "include"
$LibDir     = Join-Path $ScriptDir "lib\win"
$CMakeModuleDir = Join-Path $ScriptDir "cmake"

# ---- 路径配置 ----
$QtBase     = if ($env:QT_DIR) { $env:QT_DIR } else { "C:\Qt" }
$QtDir      = if ($env:QT_ROOT) { $env:QT_ROOT } else { Join-Path $QtBase "6.11.3\mingw_64" }
$QtDir      = (Resolve-Path -LiteralPath $QtDir).Path
if (!$ServerOnly) {
    $actual = ([version](Get-Item -LiteralPath "$QtDir\bin\Qt6Core.dll").VersionInfo.FileVersion).ToString(3)
    if ($actual -ne '6.11.3') { throw "Windows 客户端要求 Qt 6.11.3，当前为 $actual。请检查 QT_ROOT。" }
    if (!$Clean -and (Test-Path -LiteralPath "$BuildDir\Qt6Core.dll")) {
        $old = ([version](Get-Item -LiteralPath "$BuildDir\Qt6Core.dll").VersionInfo.FileVersion).ToString(3)
        if ($old -ne $actual) { throw "build 内仍有 Qt $old，请使用 .\build.ps1 -Clean 重新编译。" }
    }
}
$QtTools    = Join-Path (Split-Path (Split-Path $QtDir -Parent) -Parent) "Tools"
$MinGWDir   = if ($env:MINGW_ROOT) { $env:MINGW_ROOT } else { Join-Path $QtTools "mingw1310_64" }
$OpenSSLDir = if ($env:OPENSSL_ROOT) { $env:OPENSSL_ROOT } else { "$MinGWDir\opt" }
$CMakeBin   = "C:\Program Files\CMake\bin"
$GitBin     = "C:\Program Files\Git\bin"   # 提供 sh，供 genfkver.sh 使用

# ---- 环境设置 ----
$env:Path = "$MinGWDir\bin;$QtDir\bin;$CMakeBin;$GitBin;$env:Path"
$CMake = (Get-Command cmake.exe).Source

# CMake 4.x 要求路径用正斜杠（在 PATH 设置之后再规范化，避免影响 PATH）
$QtDir = $QtDir -replace '\\', '/'
$OpenSSLDir = $OpenSSLDir -replace '\\', '/'
$IncludeDir = $IncludeDir -replace '\\', '/'
$LibDir = $LibDir -replace '\\', '/'
$CMakeModuleDir = $CMakeModuleDir -replace '\\', '/'

# ---- 前置: 终止已有进程 ----
$exePath = Join-Path $BuildDir "FreeKill.exe"
# 只关闭本次编译的目标进程，保留其他客户端和正在运行的对局。
Get-Process -Name "FreeKill" -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -eq $exePath } |
    Stop-Process -Force

# ---- 检查依赖文件 ----
if (-not (Test-Path "$IncludeDir\lua\lua.h")) {
    throw "缺少 Lua 头文件: $IncludeDir\lua\lua.h"
}
if (-not (Test-Path "$LibDir\lua54.dll")) {
    throw "缺少 Lua DLL: $LibDir\lua54.dll"
}
if (-not (Test-Path "$LibDir\sqlite3.dll")) {
    throw "缺少 SQLite3 DLL: $LibDir\sqlite3.dll"
}
if (-not (Test-Path "$LibDir\libgit2.dll")) {
    throw "缺少 libgit2 DLL: $LibDir\libgit2.dll"
}

# ---- 步骤 1: 清理（可选） ----
if ($Clean) {
    Write-Host "[1/4] 清理旧构建..." -ForegroundColor Cyan
    if (Test-Path $BuildDir) {
        Remove-Item -Recurse -Force $BuildDir
    }
}

# 确保 stub chrono_io.h 存在（MinGW 13.1 兼容性修复）
$stubDir = Join-Path $BuildDir "_stub/bits"
if (-not (Test-Path "$stubDir\chrono_io.h")) {
    New-Item -ItemType Directory -Path $stubDir -Force | Out-Null
    "" | Out-File "$stubDir\chrono_io.h" -Encoding UTF8
}

# ---- 步骤 2: 创建 build 目录并 CMake 配置 ----
if (-not (Test-Path $BuildDir)) {
    Write-Host "[1/4] 创建 build 目录..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null
}

Write-Host "[2/4] CMake 配置..." -ForegroundColor Cyan
Push-Location $BuildDir
try {
    $CMakeArgs = @(
        "..",
        "-G", "MinGW Makefiles",
        "-DCMAKE_PREFIX_PATH=$QtDir",
        "-DQt6_DIR=$QtDir/lib/cmake/Qt6",
        "-DCMAKE_CXX_FLAGS=-I$($BuildDir -replace '\\','/')/_stub",
        "-DOPENSSL_ROOT_DIR=$OpenSSLDir",
        "-DLUA_INCLUDE_DIR=$IncludeDir/lua",
        "-DLUA_LIBRARY=$LibDir/lua54.dll",
        "-DSQLite3_INCLUDE_DIR=$IncludeDir",
        "-DSQLite3_LIBRARY=$LibDir/sqlite3.dll",
        "-DCMAKE_MODULE_PATH=$CMakeModuleDir"
    )
    if ($ServerOnly) {
        $CMakeArgs += "-DFK_SERVER_ONLY=ON"
    } else {
        $CMakeArgs += "-UFK_SERVER_ONLY"
    }
    & $CMake $CMakeArgs
    if ($LASTEXITCODE -ne 0) { throw "CMake 配置失败" }
} finally {
    Pop-Location
}

# ---- 步骤 3: 编译 ----
Write-Host "[3/4] 编译中..." -ForegroundColor Cyan
Push-Location $BuildDir
try {
    if ($env:CMAKE_BUILD_PARALLEL_LEVEL) { & $CMake --build . } else { & $CMake --build . --parallel }
    if ($LASTEXITCODE -ne 0) { throw "编译失败" }
} finally {
    Pop-Location
}

# ---- 步骤 4: 部署 DLL (可选) ----
if (-not $NoDeploy) {
    Write-Host "[4/4] 部署 DLL..." -ForegroundColor Cyan

    # 项目 DLL (客户端/服务器都需要)
    Copy-Item "$LibDir\*.dll" $BuildDir -Force

    # OpenSSL DLL (网络加密需要)
    Get-ChildItem -LiteralPath "$OpenSSLDir\bin" -Filter '*.dll' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^lib(?:crypto|ssl)[-0-9].*\.dll$' } |
        Copy-Item -Destination $BuildDir -Force

    # 仅 GUI 版需要 Qt 运行时与 QML 模块
    if (-not $ServerOnly) {
        # windeployqt (stderr 有警告时不要中断脚本)
        # 注意：windeployqt 成功时也会向 stderr 打印大量信息。在 $ErrorActionPreference="Stop"
        # 下，PowerShell 会把原生命令的 stderr 当作 NativeCommandError 抛出，导致 windeployqt
        # 进程被中断、DLL 部署不完整（exe 缺 Qt6*.dll 无法运行）。因此调用前临时改为 "Continue"。
        $WinDeployQt = Join-Path $QtDir "bin\windeployqt.exe"
        $ExePath = Join-Path $BuildDir "FreeKill.exe"
        $QmlDirCore = Join-Path $ScriptDir "packages\freekill-core\Fk"
        $QmlDirRoot = Join-Path $ScriptDir "Fk"
        $QmlDir = if (Test-Path $QmlDirCore) { $QmlDirCore } else { $QmlDirRoot }
        $deployArgs = @($ExePath, '--qmldir', $QmlDir, '--qmldir', "$ScriptDir\LunarLtk", '--qmldir', "$ScriptDir\packages")
        if ($QtAddons -ne 'Off') { $deployArgs += @('--qmldir', "$ScriptDir\test\qt-addons") }
        $oldEAP = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $deployLog = & $WinDeployQt @deployArgs 2>&1
        } finally {
            $ErrorActionPreference = $oldEAP
        }
        if ($LASTEXITCODE -ne 0) {
            $detail = ($deployLog | Select-Object -Last 10) -join [Environment]::NewLine
            throw "windeployqt 部署失败 ($LASTEXITCODE) $detail"
        }
        & "$ScriptDir\distro\win-portable\deploy-qt-addons.ps1" -QtRoot $QtDir -TargetDir $BuildDir -Mode $QtAddons
        & "$ScriptDir\distro\win-portable\deploy-web.ps1" -QtRoot $QtDir -TargetDir $BuildDir -Mode $QtAddons
    }
}

# ---- 完成 ----
Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  编译完成！可执行文件: $exePath" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green

if ($Run) {
    Write-Host ""
    Write-Host "启动 FreeKill..." -ForegroundColor Cyan
    Set-Location $ScriptDir   # FreeKill 需要从仓库根目录运行
    & $exePath
}
