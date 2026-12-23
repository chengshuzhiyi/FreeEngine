# ============================================================
#  FreeKill Windows 便携版构建
#
#  产物：<OUT_DIR>/FreeEngine-v<版本>.7z（与 Android 的 FreeEngine-v<版本>.apk 同名规则）
#        解压得到 FreeKill-release\ 目录，可整体覆盖旧版（config 与 db 保留）
#
#  环境变量（均可省略，自动探测）：
#    RELEASE_TAG   如 v0.5.25，与 CMakeLists.txt 版本不符则中止
#    QT_DIR        Qt 安装根目录（如 F:\Qt），QT_ROOT 可直接指定 mingw_64
#    MINGW_ROOT    MinGW 工具链目录
#    OPENSSL_ROOT  OpenSSL 目录
#    OUT_DIR       输出目录，默认 <仓库>\_dist
#
#  上传附件（可选，需要 CNB_TOKEN）：
#    CNB_TOKEN          CNB 访问令牌，需 repo-contents 读写权限
#    CNB_REPO_SLUG      仓库路径，如 chenshuzhiyi/freekill
#    CNB_API_ENDPOINT   API 地址，默认 https://api.cnb.cool
#    CREATE_RELEASE     设为 false 时不创建 Release，产物作为本次提交的构建附件上传
# ============================================================
param(
    [ValidateSet('Auto', 'Required', 'Off')][string]$QtAddons = 'Required',
    [switch]$NoDeploy,      # 跳过 windeployqt
    [switch]$NoCompress,    # 只组装目录，不打 7z
    [ValidateSet('Auto', 'Required', 'Off')][string]$QtWeb = 'Auto'
)

$ErrorActionPreference = "Stop"
if ($QtAddons -eq 'Off' -and !$PSBoundParameters.ContainsKey('QtWeb')) { $QtWeb = 'Off' }
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoDir   = (Resolve-Path (Join-Path $ScriptDir "..\..")).Path
$BuildDir  = Join-Path $RepoDir "build-win"
$LibDir    = Join-Path $RepoDir "lib\win"

# ------------------------------------------------------------
# 工具链定位
# ------------------------------------------------------------
function Find-Candidate([string[]]$paths, [string]$probe) {
    foreach ($p in $paths) {
        if ($p -and (Test-Path (Join-Path $p $probe))) { return $p }
    }
    return $null
}

# Windows 客户端和运行库必须使用同一补丁版本，不能回退到其他 SDK。
$qtVersion = '6.11.3'
$qtCandidates = @()
if ($env:QT_ROOT) {
    $qtCandidates += $env:QT_ROOT
} else {
    foreach ($home_ in @($env:QT_DIR, $env:QTDIR, 'C:\Qt', 'D:\Qt', 'E:\Qt', 'F:\Qt', 'G:\Qt')) {
        if (!$home_ -or !(Test-Path -LiteralPath $home_ -PathType Container)) { continue }
        $qtCandidates += Join-Path $home_ "$qtVersion\mingw_64"
        $qtCandidates += $home_
    }
}
$QtRoot = Find-Candidate $qtCandidates "bin\windeployqt.exe"
if (!$QtRoot) {
    throw "找不到 Qt $qtVersion MinGW x64。请将 QT_ROOT 指向对应的 mingw_64 目录。"
}
$QtRoot = (Resolve-Path -LiteralPath $QtRoot).Path
foreach ($name in 'Qt6Core.dll', 'windeployqt.exe') {
    $actual = ([version](Get-Item -LiteralPath "$QtRoot\bin\$name").VersionInfo.FileVersion).ToString(3)
    if ($actual -ne $qtVersion) { throw "$name 版本为 $actual，Windows 客户端要求 Qt $qtVersion，请检查 QT_ROOT。" }
}
Write-Host "[+] 使用 Qt $qtVersion：$QtRoot"

# MinGW 与 Qt 同装在 <Qt根>\Tools 下
$mingwCandidates = @()
if ($env:MINGW_ROOT) { $mingwCandidates += $env:MINGW_ROOT }
$qtPrefix = Split-Path (Split-Path $QtRoot -Parent) -Parent
foreach ($t in @("mingw1310_64", "mingw13_1_64", "mingw_64", "mingw1120_64")) {
    $mingwCandidates += (Join-Path $qtPrefix "Tools\$t")
}
$MinGWRoot = Find-Candidate $mingwCandidates "bin\g++.exe"
if (-not $MinGWRoot) {
    throw "找不到 MinGW 工具链（需含 bin\g++.exe）。请设置 MINGW_ROOT"
}

# OpenSSL 可能在 MinGW\opt 或 Qt\Tools 下
$sslCandidates = @()
if ($env:OPENSSL_ROOT) { $sslCandidates += $env:OPENSSL_ROOT }
$sslCandidates += (Join-Path $MinGWRoot "opt")
$sslCandidates += (Join-Path $qtPrefix "Tools\OpenSSLv3\Win_x64")
$sslCandidates += (Join-Path $qtPrefix "Tools\OpenSSL\Win_x64")
$OpenSSLRoot = Find-Candidate $sslCandidates "bin"
if (-not $OpenSSLRoot) {
    Write-Host "[!] 未找到 OpenSSL 目录，网络加密功能可能缺少 DLL" -ForegroundColor Yellow
}

$OutDir = if ($env:OUT_DIR) { $env:OUT_DIR } else { Join-Path $RepoDir "_dist" }

Write-Host "[+] 构建 FreeKill Windows 便携版" -ForegroundColor Cyan
Write-Host "    Qt      : $QtRoot"
Write-Host "    MinGW   : $MinGWRoot"
Write-Host "    OpenSSL : $(if ($OpenSSLRoot) { $OpenSSLRoot } else { '<未找到>' })"
Write-Host "    输出    : $OutDir"

# ------------------------------------------------------------
# 版本号
# ------------------------------------------------------------
$cmakeText = Get-Content (Join-Path $RepoDir "CMakeLists.txt") -Raw -Encoding UTF8
if ($cmakeText -notmatch 'project\(FreeKill VERSION ([0-9]+\.[0-9]+\.[0-9]+)\)') {
    throw "无法从 CMakeLists.txt 读取项目版本"
}
$Version = $Matches[1]
if ($env:RELEASE_TAG) {
    if ($env:RELEASE_TAG.TrimStart("v") -ne $Version) {
        throw "RELEASE_TAG=$($env:RELEASE_TAG) 与源码版本 v$Version 不一致"
    }
}
Write-Host "[+] 版本 v$Version"

# ------------------------------------------------------------
# 环境预检
# ------------------------------------------------------------
foreach ($f in @("include\lua\lua.h", "lib\win\lua54.dll", "lib\win\sqlite3.dll", "lib\win\libgit2.dll")) {
    if (-not (Test-Path (Join-Path $RepoDir $f))) {
        throw "缺少依赖文件: $f（子模块或 lib/win 是否完整？）"
    }
}

# CMake：PATH → Qt 自带 → 常见安装目录
$cmakeExe = (Get-Command cmake -ErrorAction SilentlyContinue).Source
if (-not $cmakeExe) {
    $cmakeCandidates = @(
        (Join-Path $qtPrefix "Tools\CMake_64\bin\cmake.exe"),
        (Join-Path $qtPrefix "Tools\CMake\bin\cmake.exe"),
        "C:\Program Files\CMake\bin\cmake.exe",
        "C:\Program Files (x86)\CMake\bin\cmake.exe"
    )
    $cmakeExe = $cmakeCandidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}
if (-not $cmakeExe) {
    throw "找不到 cmake.exe。请安装 CMake 或在 PATH 中提供"
}
$env:Path = "$(Split-Path $cmakeExe -Parent);$env:Path"

# 7-Zip：PATH → 注册表 → 常见安装目录
$sevenZip = $null
$sevenZipCmd = Get-Command 7z -ErrorAction SilentlyContinue
if ($sevenZipCmd) {
    $sevenZip = $sevenZipCmd.Source
} else {
    foreach ($reg in @("HKLM:\SOFTWARE\7-Zip", "HKLM:\SOFTWARE\WOW6432Node\7-Zip")) {
        if (Test-Path $reg) {
            $dir = (Get-ItemProperty $reg -ErrorAction SilentlyContinue).Path
            if ($dir -and (Test-Path (Join-Path $dir "7z.exe"))) {
                $sevenZip = Join-Path $dir "7z.exe"
                break
            }
        }
    }
}
if (-not $sevenZip) {
    foreach ($p in @(
        "C:\Program Files\7-Zip\7z.exe",
        "C:\Program Files (x86)\7-Zip\7z.exe",
        "D:\Program Files\7-Zip\7z.exe",
        "E:\Program Files\7-Zip\7z.exe",
        "F:\Program Files\7-Zip\7z.exe",
        "F:\7-Zip\7z.exe",
        "D:\7-Zip\7z.exe"
    )) {
        if (Test-Path $p) { $sevenZip = $p; break }
    }
}
if (-not $sevenZip) {
    if (-not $NoCompress) {
        throw "找不到 7z.exe。请安装 7-Zip（https://7-zip.org/），或改用 -NoCompress 只组装目录"
    }
    Write-Host "[!] 未找到 7-Zip，但使用了 -NoCompress，可继续" -ForegroundColor Yellow
} else {
    Write-Host "[+] 7-Zip：$sevenZip"
}

$env:Path = "$MinGWRoot\bin;$QtRoot\bin;$env:Path"
$env:CC  = Join-Path $MinGWRoot "bin\gcc.exe"
$env:CXX = Join-Path $MinGWRoot "bin\g++.exe"
$env:RC  = Join-Path $MinGWRoot "bin\windres.exe"

# MinGW 13.1 缺 <chrono_io.h>，补空 stub（放构建目录，不污染 include/ 子模块）
$stubRoot = Join-Path $BuildDir "_stub"

Set-Content (Join-Path $RepoDir "fk_ver") $Version

$LRelease = Join-Path $QtRoot "bin\lrelease.exe"
if (Test-Path $LRelease) {
    foreach ($ts in @("zh_CN", "en_US", "vi_VN")) {
        & $LRelease (Join-Path $RepoDir "lang\$ts.ts") -qm (Join-Path $RepoDir "$ts.qm")
    }
} else {
    Write-Host "[!] 未找到 lrelease.exe，翻译文件将由 CMake 生成" -ForegroundColor Yellow
}

# ------------------------------------------------------------
# 配置 + 编译
# ------------------------------------------------------------
if (Test-Path $BuildDir) { Remove-Item -Recurse -Force $BuildDir }

# 必须在清空构建目录之后创建，否则会被一并删除
$bitsDir = Join-Path $stubRoot "bits"
New-Item -ItemType Directory -Path $bitsDir -Force | Out-Null
if (-not (Test-Path (Join-Path $bitsDir "chrono_io.h"))) {
    "" | Out-File (Join-Path $bitsDir "chrono_io.h") -Encoding UTF8
}

Write-Host "[1/3] CMake 配置" -ForegroundColor Cyan
$cmakeArgs = @(
    "-S", $RepoDir,
    "-B", $BuildDir,
    "-G", "MinGW Makefiles",
    "-DCMAKE_BUILD_TYPE=MinSizeRel",
    "-DQt6_DIR=$($QtRoot -replace '\\','/')/lib/cmake/Qt6",
    "-DCMAKE_PREFIX_PATH=$($QtRoot -replace '\\','/')",
    "-DLUA_INCLUDE_DIR=$((Join-Path $RepoDir 'include\lua') -replace '\\','/')",
    "-DLUA_LIBRARY=$((Join-Path $LibDir 'lua54.dll') -replace '\\','/')",
    "-DSQLite3_INCLUDE_DIR=$((Join-Path $RepoDir 'include') -replace '\\','/')",
    "-DSQLite3_LIBRARY=$((Join-Path $LibDir 'sqlite3.dll') -replace '\\','/')",
    "-DCMAKE_CXX_FLAGS=-I$($stubRoot -replace '\\','/')",
    "-DCMAKE_C_FLAGS=-I$($stubRoot -replace '\\','/')"
)
if ($OpenSSLRoot) {
    $cmakeArgs += "-DOPENSSL_ROOT_DIR=$($OpenSSLRoot -replace '\\','/')"
}
& cmake @cmakeArgs
if ($LASTEXITCODE -ne 0) { throw "CMake 配置失败" }

Write-Host "[2/3] 编译" -ForegroundColor Cyan
if ($env:CMAKE_BUILD_PARALLEL_LEVEL) {
    & cmake --build $BuildDir
} else {
    & cmake --build $BuildDir --parallel
}
if ($LASTEXITCODE -ne 0) { throw "编译失败" }

$ExePath = Join-Path $BuildDir "FreeKill.exe"
if (-not (Test-Path $ExePath)) { throw "未生成 FreeKill.exe" }

# ------------------------------------------------------------
# 组装便携目录：<OutDir>\FreeKill-release\
# ------------------------------------------------------------
Write-Host "[3/3] 组装与打包" -ForegroundColor Cyan
$StageDir = Join-Path $OutDir "FreeKill-release"
if (Test-Path $StageDir) { Remove-Item -Recurse -Force $StageDir }
New-Item -ItemType Directory -Path $StageDir -Force | Out-Null

Copy-Item $ExePath $StageDir

# 运行时资源目录，缺任一项都会启动失败或功能缺失
$resourceDirs = @("lua", "ltk", "LunarLtk", "Fk", "image", "audio", "fonts", "server", "client", "packages")
foreach ($d in $resourceDirs) {
    $src = Join-Path $RepoDir $d
    if (-not (Test-Path $src)) {
        throw "缺少资源目录: $d（FreeKill 无法启动）"
    }
    Copy-Item -Recurse $src (Join-Path $StageDir $d)
}

# 上游源码仓库不进发行包
foreach ($excluded in @("freekill-asio", "freekill-core")) {
    $p = Join-Path $StageDir "packages\$excluded"
    if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}

Copy-Item (Join-Path $RepoDir "freekill.server.config.json.example") $StageDir -ErrorAction SilentlyContinue
Copy-Item (Join-Path $RepoDir "waiting_tips.txt") $StageDir -ErrorAction SilentlyContinue

# 客户端按各目录中的 init.sql 自建数据库。手动覆盖更新也必须保留玩家的启用状态和存档。
Get-ChildItem -LiteralPath $StageDir -Recurse -File -Force |
    Where-Object { $_.Name -match '\.db(?:-wal|-shm|-journal|\.lock)?$' } |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }

# ------------------------------------------------------------
# server-list.json（程序从工作目录读取，缺失为空数组）
# ------------------------------------------------------------
$serverListDest = Join-Path $StageDir "server-list.json"
$serverListSrc = Join-Path $RepoDir "server-list.json"
# 三端（Android/Linux/Windows）共用同一地址
$serverListRepo = if ($env:SERVER_LIST_REPO) { $env:SERVER_LIST_REPO } else { "https://cnb.cool/chenshuzhiyi/freekill-server-list.git" }
$serverListUrl  = if ($env:SERVER_LIST_URL)  { $env:SERVER_LIST_URL }  else { "https://cnb.cool/chenshuzhiyi/freekill-server-list/-/git/raw/master/server-list.json" }

$serverListJson = $null
if (Test-Path $serverListSrc) {
    $serverListJson = Get-Content $serverListSrc -Raw -Encoding UTF8
    Write-Host "[+] server-list.json 取自仓库根目录"
} else {
    # 优先 sparse clone，不依赖 raw 直链格式
    $tmpRepo = Join-Path ([IO.Path]::GetTempPath()) ("fk-server-list-" + [guid]::NewGuid().ToString("N"))
    $oldEAP2 = $ErrorActionPreference
    $ErrorActionPreference = "Continue"   # git 进度输出走 stderr，Stop 模式会误判
    try {
        & git clone --depth 1 --filter=blob:none --sparse $serverListRepo $tmpRepo 2>&1 | Out-Null
        # --sparse 已检出根目录文件，不能把文件名当成稀疏检出的目录。
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath "$tmpRepo\server-list.json" -PathType Leaf)) {
            $serverListJson = Get-Content -LiteralPath "$tmpRepo\server-list.json" -Raw -Encoding UTF8
            Write-Host "[+] server-list.json 取自 CNB 仓库：$serverListRepo"
        }
    } finally {
        $ErrorActionPreference = $oldEAP2
        if ((Test-Path -LiteralPath $tmpRepo) -and (Resolve-Path -LiteralPath $tmpRepo).Path -eq $tmpRepo -and
            [IO.Path]::GetDirectoryName($tmpRepo) -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
            Remove-Item -LiteralPath $tmpRepo -Recurse -Force
        }
    }
    if (!$serverListJson) {
        try {
            $resp = Invoke-WebRequest -Uri $serverListUrl -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
            $resp.Content | ConvertFrom-Json -ErrorAction Stop | Out-Null
            $serverListJson = $resp.Content
            Write-Host "[+] server-list.json 已下载：$serverListUrl"
        } catch {
            Write-Host "[!] 获取服务器列表失败（$serverListRepo），写入空列表占位" -ForegroundColor Yellow
        }
    }
}
if (-not $serverListJson) { $serverListJson = "[]" }
try {
    $null = $serverListJson | ConvertFrom-Json
} catch {
    Write-Host "[!] server-list.json 内容非法，已重置为空数组" -ForegroundColor Yellow
    $serverListJson = "[]"
}
[System.IO.File]::WriteAllText($serverListDest, $serverListJson, [System.Text.UTF8Encoding]::new($false))

# 项目自带 DLL
Copy-Item (Join-Path $LibDir "*.dll") $StageDir

# libsoloud.dll 由 CMake 输出到构建根目录，不在 lib/win 内
$slnDlls = @(Get-ChildItem $BuildDir -Filter "libsoloud*.dll" -Recurse -File -ErrorAction SilentlyContinue)
if ($slnDlls.Count -eq 0) {
    throw "构建目录未生成 libsoloud.dll，SoLoud 目标可能未参与编译"
}
foreach ($d in $slnDlls) {
    Copy-Item $d.FullName $StageDir -Force
    Write-Host "[+] SoLoud: $($d.Name)"
}

Copy-Item (Join-Path $RepoDir "fk_ver") $StageDir

# 打包前用 Qt 的 lrelease 重新生成 qm，否则 ts 改了依旧会打包上次的旧翻译
$lrelease = Join-Path $QtRoot "bin\lrelease.exe"
if (Test-Path $lrelease) {
    foreach ($tsName in @("zh_CN", "en_US", "vi_VN")) {
        $tsFile = Join-Path $RepoDir "lang\$tsName.ts"
        if (Test-Path $tsFile) {
            & $lrelease $tsFile -qm (Join-Path $RepoDir "$tsName.qm") | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Host "[!] lrelease 失败：$tsName" -ForegroundColor Yellow
            }
        }
    }
} else {
    Write-Host "[!] 未找到 lrelease.exe，将使用现有 qm" -ForegroundColor Yellow
}

foreach ($qm in @("zh_CN.qm", "en_US.qm", "vi_VN.qm")) {
    foreach ($base in @($RepoDir, $BuildDir)) {
        $src = Join-Path $base $qm
        if (Test-Path $src) { Copy-Item $src $StageDir -Force; break }
    }
}

# 仅复制 OpenSSL，避免 opt 目录的同名 MinGW 运行库覆盖 Qt 配套版本。
if ($OpenSSLRoot) {
    $sslBin = Join-Path $OpenSSLRoot "bin"
    if (Test-Path $sslBin) {
        Get-ChildItem -LiteralPath $sslBin -Filter '*.dll' -File |
            Where-Object { $_.Name -match '^lib(?:crypto|ssl)[-0-9].*\.dll$' } |
            Copy-Item -Destination $StageDir -Force
    }
}

# windeployqt 成功时也向 stderr 输出，Stop 模式会误判，需临时改 Continue
if (-not $NoDeploy) {
    Write-Host "[*] windeployqt 部署 Qt 运行时" -ForegroundColor Cyan
    $oldEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $deployArgs = @((Join-Path $StageDir "FreeKill.exe"), '--qmldir', $StageDir, '--no-translations')
        if ($QtAddons -ne 'Off') {
            $deployArgs += @('--qmldir', (Join-Path $RepoDir 'test\qt-addons'))
        }
        $deployLog = & (Join-Path $QtRoot "bin\windeployqt.exe") @deployArgs 2>&1
    } finally {
        $ErrorActionPreference = $oldEAP
    }
    if ($LASTEXITCODE -ne 0) {
        $detail = ($deployLog | Select-Object -Last 10) -join [Environment]::NewLine
        throw "windeployqt 部署失败 ($LASTEXITCODE) $detail"
    }

    if (-not (Test-Path (Join-Path $StageDir "Qt6Core.dll"))) {
        throw "windeployqt 未部署 Qt6Core.dll，请检查 $QtRoot"
    }
    if (-not (Test-Path (Join-Path $StageDir "platforms\qwindows.dll"))) {
        throw "windeployqt 未部署 platforms\qwindows.dll，程序无法启动"
    }
    & "$ScriptDir\deploy-qt-addons.ps1" -QtRoot $QtRoot -TargetDir $StageDir -Mode $QtAddons -SevenZip $sevenZip
    & "$ScriptDir\deploy-web.ps1" -QtRoot $QtRoot -TargetDir $StageDir -Mode $QtWeb
}

# ------------------------------------------------------------
# 完整性校验
# ------------------------------------------------------------
$required = @(
    "FreeKill.exe", "fk_ver",
    "lua54.dll", "sqlite3.dll", "libgit2.dll", "libsoloud.dll",
    "Fk\Base\AppUtil.qml", "ltk\init.lua", "LunarLtk\qmldir",
    "image\icon.png", "packages\standard", "audio",
    "packages\init.sql", "client\init.sql", "server\init.sql", "server\gamedb_init.sql"
)
if (!$NoDeploy) { $required += 'Qt6Core.dll', 'platforms\qwindows.dll' }
foreach ($r in $required) {
    if (-not (Test-Path (Join-Path $StageDir $r))) {
        throw "打包缺少必需内容: $r"
    }
}

# tls 插件必须与部署的 Qt 同版本
if (!$NoDeploy) {
    $tlsDir = Join-Path $StageDir "tls"
    $tlsDlls = @(Get-ChildItem -LiteralPath $tlsDir -Filter *.dll -File -ErrorAction SilentlyContinue)
    if ($tlsDlls.Count -eq 0) {
        throw "打包缺少 tls 插件，客户端将无法访问 https"
    }
    foreach ($dll in $tlsDlls) {
        $ver = $dll.VersionInfo.FileVersion
        if (!$ver) { throw "无法读取 tls 插件版本: $($dll.Name)" }
        if (([version]$ver).ToString(3) -ne $qtVersion) {
            throw "tls 插件 $($dll.Name) 版本为 $ver，与 Qt $qtVersion 不一致（混入了其它 Qt 版本的 tls 后端）"
        }
    }
    if (-not (Test-Path (Join-Path $tlsDir "qschannelbackend.dll"))) {
        throw "打包缺少 tls\qschannelbackend.dll，Windows 上没有可用的 TLS 后端"
    }
}
$verifyPortable = $QtAddons -eq 'Required' -and !$NoDeploy
if ($verifyPortable) {
    & "$ScriptDir\deploy-qt-addons.ps1" -Verify -TargetDir $StageDir
}

$packedVer = (Get-Content (Join-Path $StageDir "fk_ver") -TotalCount 1).Trim() -replace '^v', ''
if ($packedVer -ne $Version) {
    throw "打包内容版本 $packedVer 与源码版本 $Version 不一致"
}
Write-Host "[+] 已核验打包版本：v$packedVer"

$sizeMB = [math]::Round(((Get-ChildItem $StageDir -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 1)
Write-Host "[+] 便携目录大小：$sizeMB MB"

# ------------------------------------------------------------
# 压缩
# ------------------------------------------------------------
if ($NoCompress) {
    Write-Host "[*] 跳过压缩（-NoCompress），目录：$StageDir" -ForegroundColor Yellow
    return
}

$Archive = Join-Path $OutDir "FreeEngine-v$Version.7z"
if (Test-Path $Archive) { Remove-Item $Archive -Force }
& $sevenZip a -t7z $Archive $StageDir -r -mx=9 -m0=LZMA2 -ms=10m -mf=on -mhc=on -mmt=on | Out-Null
if ($LASTEXITCODE -ne 0) { throw "7z 压缩失败" }

# 额外产出 zip：客户端优先用它做零依赖覆盖更新（Windows 10+ 自带 tar.exe 可解压）
$ZipArchive = Join-Path $OutDir "FreeEngine-v$Version.zip"
if (Test-Path $ZipArchive) { Remove-Item $ZipArchive -Force }
try {
    Write-Host "[*] 生成 zip：$ZipArchive" -ForegroundColor Cyan
    Compress-Archive -Path $StageDir -DestinationPath $ZipArchive -CompressionLevel Optimal -Force
    Write-Host "[+] zip：$ZipArchive" -ForegroundColor Green
} catch {
    # 同版本覆盖发布时，旧 ZIP 可能仍被客户端优先下载。
    if ($verifyPortable) { throw "生成更新 ZIP 失败，已停止发布：$($_.Exception.Message)" }
    Write-Host "[!] 生成 zip 失败：$($_.Exception.Message)" -ForegroundColor Yellow
    $ZipArchive = $null
}

# 发布前检查实际下发的文件。不能在上面的 catch 中吞掉 zip 校验失败。
$artifacts = @($Archive)
if ($ZipArchive) { $artifacts += $ZipArchive }
if (!$verifyPortable) {
    Write-Host "[*] 调试包未强制校验 Qt 扩展，仅保留在本机，跳过上传：$OutDir" -ForegroundColor Yellow
    return
}
& "$ScriptDir\deploy-qt-addons.ps1" -Verify -TargetDir $StageDir -Archive $artifacts -SevenZip $sevenZip

Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  完成: $Archive" -ForegroundColor Green
if ($ZipArchive) { Write-Host "  完成: $ZipArchive" -ForegroundColor Green }
Write-Host "  解压得到 FreeKill-release 目录，可直接覆盖旧版" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green

# ------------------------------------------------------------
# 上传到 Release 附件
#
# 自托管节点无 Docker，直接调 Open API，三步：
#   1. GET  /{repo}/-/releases/tags/{tag}            取 release_id
#   2. POST /{repo}/-/releases/{release_id}/asset-upload-url
#           {asset_name, size, overwrite, ttl} -> {upload_url, verify_url}
#   3. PUT  <upload_url>                             上传文件
#      POST <verify_url>                             确认
# ------------------------------------------------------------
$apiBase = if ($env:CNB_API_ENDPOINT) { $env:CNB_API_ENDPOINT.TrimEnd('/') } else { "https://api.cnb.cool" }
$repo    = $env:CNB_REPO_SLUG
# 接口 produces 为 application/vnd.cnb.api+json，必须显式声明
$headers = @{
    Authorization = "Bearer $($env:CNB_TOKEN)"
    Accept        = "application/vnd.cnb.api+json"
}
$uploads = Get-Item -LiteralPath $artifacts

# 仅构建模式：产物上传为本次提交的构建附件，不创建/更新 Release
if ($env:CREATE_RELEASE -eq "false") {
    if (-not $env:CNB_TOKEN -or -not $repo -or -not $env:CNB_COMMIT) {
        Write-Host "[*] 缺少 CNB_TOKEN / CNB_REPO_SLUG / CNB_COMMIT，跳过构建附件上传" -ForegroundColor Yellow
        return
    }
    foreach ($file in $uploads) {
        Write-Host "[+] 上传 $($file.Name) 为构建附件（commit $($env:CNB_COMMIT)）"
        try {
            $form = @{
                asset_name = $file.Name
                size       = $file.Length
                ttl        = 0
            } | ConvertTo-Json -Compress

            $slot = Invoke-RestMethod -Method Post `
                -Uri "$apiBase/$repo/-/git/commit-assets/$($env:CNB_COMMIT)/asset-upload-url" `
                -Headers $headers -ContentType "application/json" -Body $form -ErrorAction Stop
            if (-not $slot.upload_url) { throw "未返回 upload_url" }

            # 上传到预签名地址，不带 Authorization
            Invoke-RestMethod -Method Put -Uri $slot.upload_url -InFile $file.FullName `
                -ContentType "application/octet-stream" -ErrorAction Stop | Out-Null

            if ($slot.verify_url) {
                $verify = [string]$slot.verify_url
                if ($verify -notmatch '[?&]ttl=') { $verify = $verify + '?ttl=0' }
                Invoke-RestMethod -Method Post -Uri $verify -Headers $headers -ErrorAction Stop | Out-Null
            }

            Write-Host "[+] 已上传 $($file.Name)" -ForegroundColor Green
        } catch {
            Write-Host "[!] 上传 $($file.Name) 失败：$($_.Exception.Message)" -ForegroundColor Yellow
            if ($_.ErrorDetails.Message) { Write-Host "    $($_.ErrorDetails.Message)" -ForegroundColor Yellow }
            Write-Host "    构建产物仍保存在：$($file.FullName)" -ForegroundColor Yellow
            throw
        }
    }
    return
}

if (-not $env:CNB_TOKEN -or -not $env:RELEASE_TAG -or -not $repo) {
    Write-Host "[*] 缺少 CNB_TOKEN / RELEASE_TAG / CNB_REPO_SLUG，跳过上传" -ForegroundColor Yellow
    return
}
$tag = $env:RELEASE_TAG

foreach ($file in $uploads) {
    Write-Host "[+] 上传 $($file.Name) 到 Release $tag"

    try {
        $rel = Invoke-RestMethod -Method Get -Uri "$apiBase/$repo/-/releases/tags/$tag" `
            -Headers $headers -ErrorAction Stop
        $releaseId = $rel.id
        Write-Host "[*] release_id: $releaseId"
        if (-not $releaseId) { throw "未获取到 release_id" }

        $form = @{
            asset_name = $file.Name
            size       = $file.Length
            overwrite  = $true
            ttl        = 0
        } | ConvertTo-Json -Compress

        $slot = Invoke-RestMethod -Method Post `
            -Uri "$apiBase/$repo/-/releases/$releaseId/asset-upload-url" `
            -Headers $headers -ContentType "application/json" -Body $form -ErrorAction Stop
        Write-Host "[*] upload_url 已获取，verify_url=$(if ($slot.verify_url) { '有' } else { '无' })"
        if (-not $slot.upload_url) { throw "未返回 upload_url" }

        # 上传到预签名地址，不带 Authorization
        Invoke-RestMethod -Method Put -Uri $slot.upload_url -InFile $file.FullName `
            -ContentType "application/octet-stream" -ErrorAction Stop | Out-Null

        if ($slot.verify_url) {
            Invoke-RestMethod -Method Post -Uri $slot.verify_url `
                -Headers $headers -ContentType "application/json" -Body '{"ttl":0}' `
                -ErrorAction Stop | Out-Null
        }

        Write-Host "[+] 已上传 $($file.Name)" -ForegroundColor Green
    } catch {
        Write-Host "[!] 上传 $($file.Name) 失败：$($_.Exception.Message)" -ForegroundColor Yellow
        if ($_.ErrorDetails.Message) { Write-Host "    $($_.ErrorDetails.Message)" -ForegroundColor Yellow }
        Write-Host "    构建产物仍保存在：$($file.FullName)" -ForegroundColor Yellow
        throw
    }
}
