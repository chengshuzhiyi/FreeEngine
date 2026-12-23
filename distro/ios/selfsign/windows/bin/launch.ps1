param(
    [switch]$ResetCache,
    [switch]$CleanAll
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
try { $Host.UI.RawUI.WindowTitle = '新月引擎 (FreeEngine) iOS 一键自签助手' } catch {}

$rootDir = Split-Path -Parent $PSScriptRoot
$iloaderExe = Join-Path $PSScriptRoot 'iloader.exe'
$ipaDir = Join-Path $rootDir '安装包'
$ipaFile = $null
if (Test-Path -LiteralPath $ipaDir) {
    $ipaFile = Get-ChildItem -LiteralPath $ipaDir -Filter '*.ipa' -File -ErrorAction SilentlyContinue |
        Sort-Object Name | Select-Object -First 1
}
$ipaPath = if ($ipaFile) { $ipaFile.FullName } else { $null }
$roamingDir = Join-Path $env:APPDATA 'me.nabdev.iloader'
$localDir = Join-Path $env:LOCALAPPDATA 'me.nabdev.iloader'

# 自动解除 QQ 群文件 / 浏览器下载后的 Zone.Identifier 拦截标记
try {
    Get-ChildItem -Path $rootDir -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
} catch {}

function Stop-Iloader {
    $running = Get-Process -Name 'iloader' -ErrorAction SilentlyContinue
    if ($running) {
        $running | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 600
    }
}

function Clear-AllIloaderTraces {
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Yellow
    Write-Host '        正在清理本机所有 iloader 登录凭据与痕迹' -ForegroundColor Yellow
    Write-Host '============================================================' -ForegroundColor Yellow
    Stop-Iloader

    # 仅解析并删除 Windows 凭据管理器中以 .iloader 结尾的条目，绝不影响系统其他凭据
    $cmdOut = cmdkey.exe /list 2>&1
    $deletedCount = 0
    foreach ($line in $cmdOut) {
        if ($line -match 'target=([^\s]+\.iloader)\s*$') {
            $targetName = $Matches[1].Trim()
            $null = cmdkey.exe "/delete:$targetName" 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  [√] 已删除凭据: $targetName" -ForegroundColor Green
                $deletedCount++
            }
        }
    }
    $global:LASTEXITCODE = 0
    if ($deletedCount -eq 0) {
        Write-Host '  [i] 凭据管理器中未发现 .iloader 残留条目' -ForegroundColor DarkGray
    }

    foreach ($dir in @($roamingDir, $localDir)) {
        if (Test-Path $dir) {
            try {
                Remove-Item -Path $dir -Recurse -Force -ErrorAction Stop
                Write-Host "  [√] 已删除目录: $dir" -ForegroundColor Green
            } catch {
                Write-Host "  [!] 删除目录失败（可能被占用）: $dir" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [i] 目录不存在（无需清理）: $dir" -ForegroundColor DarkGray
        }
    }

    Write-Host ''
    Write-Host '[√] 清理完成！本机已不再保留任何 Apple ID 登录凭据、私钥或配对缓存。' -ForegroundColor Green
    Write-Host '    （不影响你手机上已安装好的新月引擎 App）' -ForegroundColor DarkGray
    Write-Host ''
}

if ($CleanAll) {
    Clear-AllIloaderTraces
    exit 0
}

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host '    新月引擎 (FreeEngine) iOS 一键自签助手' -ForegroundColor Cyan
Write-Host "    安装包：$(if ($ipaFile) { $ipaFile.Name } else { '自动获取最新版本' })" -ForegroundColor DarkCyan
Write-Host '============================================================' -ForegroundColor Cyan
Write-Host ''

# 系统位数检测
if (-not [Environment]::Is64BitOperatingSystem) {
    Write-Host '[×] 检测到当前为 32 位 Windows 系统！' -ForegroundColor Red
    Write-Host '    iloader 仅支持 64 位 Windows 8/10/11，请更换 64 位电脑再试。' -ForegroundColor Yellow
    exit 1
}

if (-not (Test-Path $iloaderExe)) {
    Write-Host "[×] 未找到主程序: $iloaderExe" -ForegroundColor Red
    exit 1
}
if (-not $ipaPath -or -not (Test-Path -LiteralPath $ipaPath)) {
    # 自签助手与版本无关：本地没有 IPA 时自动从官方 Release 获取最新 iOS 安装包
    Write-Host '[i] 本地未找到 IPA，正在获取最新版 iOS 安装包信息...' -ForegroundColor DarkGray
    $cnbBase = 'https://cnb.cool/chenshuzhiyi/fox/FreeEngine'
    $manifestUrl = "$cnbBase/-/git/raw/update-manifest/update.json"
    $releasePage = "$cnbBase/-/releases"
    $temp = $null
    try {
        $downloadUrl = $null
        $assetName = $null
        $relTag = ''
        $manifest = Invoke-RestMethod -Uri $manifestUrl -TimeoutSec 25 -Headers @{ 'User-Agent' = 'FreeEngine-selfsign' }
        $releases = @($manifest.releases | Where-Object { $_ -and $_.draft -ne $true -and $_.is_draft -ne $true })
        if ($releases.Count -eq 0) { throw '发布清单为空' }

        foreach ($rel in $releases) {
            $tag = [string]$rel.tag_name
            if (-not $tag) { continue }
            foreach ($a in @($rel.assets)) {
                if ($a -and $a.name -and ([string]$a.name -match '-ios-arm64\.ipa$')) {
                    $relTag = $tag
                    $assetName = [string]$a.name
                    if ($a.browser_download_url) {
                        $downloadUrl = [string]$a.browser_download_url
                    } elseif ($a.path) {
                        $downloadUrl = 'https://cnb.cool' + [string]$a.path
                    }
                    break
                }
            }
            if ($downloadUrl) { break }

            # update.json 可能早于 iOS 附件上传：从正确的 Release 页面解析实际附件路径
            $tagPage = "$cnbBase/-/releases/tag/$tag"
            try {
                $page = (Invoke-WebRequest -Uri $tagPage -UseBasicParsing -TimeoutSec 25 -Headers @{ 'User-Agent' = 'FreeEngine-selfsign' }).Content
                $match = [regex]::Match($page, '/chenshuzhiyi/fox/FreeEngine/-/releases/download/[^"''\s\\]+-ios-arm64\.ipa')
                if ($match.Success) {
                    $relTag = $tag
                    $assetName = Split-Path -Leaf $match.Value
                    $downloadUrl = 'https://cnb.cool' + $match.Value
                    break
                }
            } catch {}
        }
        if (-not $downloadUrl -or -not $assetName) { throw '官方 Release 中没有找到 iOS 安装包' }
        if ($relTag) { $releasePage = "$cnbBase/-/releases/tag/$relTag" }

        New-Item -ItemType Directory -Force -Path $ipaDir | Out-Null
        $target = Join-Path $ipaDir $assetName
        $temp = "$target.downloading"
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        Write-Host "    最新版本：$relTag，正在下载 $assetName（约 70 MB）..." -ForegroundColor Cyan
        $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
        if ($curl) {
            & $curl.Source -fL --retry 3 --connect-timeout 20 -o $temp $downloadUrl
        } else {
            Invoke-WebRequest -Uri $downloadUrl -OutFile $temp -UseBasicParsing -TimeoutSec 300
        }
        if (-not (Test-Path -LiteralPath $temp) -or (Get-Item -LiteralPath $temp).Length -lt 1048576) {
            throw '下载失败或文件不完整'
        }
        Move-Item -LiteralPath $temp -Destination $target -Force
        $ipaPath = $target
        $ipaFile = Get-Item -LiteralPath $target
        Write-Host "    [√] 已获取：$($ipaFile.Name)" -ForegroundColor Green
    } catch {
        if ($temp -and (Test-Path -LiteralPath $temp)) {
            Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        }
        Write-Host "[×] 自动获取最新 iOS 安装包失败：$($_.Exception.Message)" -ForegroundColor Red
        Write-Host "    请前往 $releasePage 手动下载名称形如 FreeEngine-<版本>-ios-arm64.ipa 的文件，" -ForegroundColor Yellow
        Write-Host '    放到本工具目录下的「安装包」文件夹后重新运行。' -ForegroundColor Yellow
        exit 1
    }
}

# 1. 自动写入中文界面与新版 Anisette 验证服务器配置（无 BOM UTF-8）
Write-Host '[1/5] 正在配置简体中文界面与新版验证服务器...' -ForegroundColor White
$running = Get-Process -Name 'iloader' -ErrorAction SilentlyContinue
if ($running) {
    Write-Host '      检测到已有运行中的 iloader，正在重启以应用配置...' -ForegroundColor DarkGray
    Stop-Iloader
}

$roamingPref = Join-Path $roamingDir 'preferences.json'
$isFirstRunOnPC = -not (Test-Path $roamingPref)

function Update-IloaderPrefs([string]$dirPath) {
    if (-not (Test-Path $dirPath)) {
        New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
    }
    $prefFile = Join-Path $dirPath 'preferences.json'
    $cfg = @{}
    if (Test-Path $prefFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($prefFile, [System.Text.Encoding]::UTF8)
            $parsed = $raw | ConvertFrom-Json
            if ($parsed) {
                foreach ($prop in $parsed.PSObject.Properties) {
                    $cfg[$prop.Name] = $prop.Value
                }
            }
        } catch {
            $cfg = @{}
        }
    }
    $cfg['lang'] = 'zh_cn'
    $cfg['anisetteServer3-1'] = 'mac-ani.jkcoxson.com'
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $jsonText = $cfg | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText($prefFile, $jsonText, $utf8NoBom)
}

Update-IloaderPrefs $roamingDir
Update-IloaderPrefs $localDir

if ($ResetCache -or $isFirstRunOnPC) {
    $null = cmdkey.exe /delete:ani_state.iloader 2>&1
    $global:LASTEXITCODE = 0
    if ($ResetCache) {
        Write-Host '      [√] 已强制清理本地 Anisette 验证缓存' -ForegroundColor Green
    }
}
Write-Host '      [√] 已设为简体中文 + mac-ani.jkcoxson.com（新版协议）' -ForegroundColor Green
Write-Host ''

# 2. 检测 Microsoft Edge WebView2 运行时（防止精简版 Win10 打不开界面）
Write-Host '[2/5] 正在检测 WebView2 界面运行时...' -ForegroundColor White
$wvKeys = @(
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
    'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
    'HKCU:\Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
)
$wvVersion = $null
foreach ($k in $wvKeys) {
    if (Test-Path $k) {
        $pv = (Get-ItemProperty -Path $k -ErrorAction SilentlyContinue).pv
        if ($pv -and $pv -ne '0.0.0.0') {
            $wvVersion = $pv
            break
        }
    }
}
if ($wvVersion) {
    Write-Host "      [√] 已安装 WebView2 运行时 ($wvVersion)" -ForegroundColor Green
} else {
    Write-Host '      [!] 当前系统缺少 Microsoft Edge WebView2 运行时（精简版 Win10 常见，缺失会导致界面白屏或打不开）。' -ForegroundColor Yellow
    $wvChoice = Read-Host '      是否立即从微软官方自动下载并静默安装 WebView2？[回车自动安装 / 输入 N 跳过]'
    if ($wvChoice -notmatch '^[Nn]') {
        $wvTemp = Join-Path $env:TEMP 'webview2_setup'
        try {
            if (Test-Path $wvTemp) { Remove-Item -Path $wvTemp -Recurse -Force -ErrorAction SilentlyContinue }
            New-Item -ItemType Directory -Path $wvTemp -Force | Out-Null
            $wvExe = Join-Path $wvTemp 'MicrosoftEdgeWebview2Setup.exe'
            Write-Host '      正在从微软官方下载 WebView2 安装器（约 1.7 MB）...' -ForegroundColor Cyan
            curl.exe -fL --retry 3 -o $wvExe 'https://go.microsoft.com/fwlink/p/?LinkId=2124703'
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path $wvExe)) {
                throw "下载 WebView2 失败（退出码 $LASTEXITCODE）"
            }
            Write-Host '      正在静默安装 WebView2 运行时（请稍候，弹窗请点“是”）...' -ForegroundColor Cyan
            Start-Process -FilePath $wvExe -ArgumentList '/silent /install' -Wait
            Write-Host '      [√] WebView2 运行时安装完成！' -ForegroundColor Green
        } catch {
            Write-Host "      [!] 自动安装 WebView2 失败: $($_.Exception.Message)" -ForegroundColor Yellow
            Write-Host '      你也可以手动访问微软官网搜索“WebView2 Runtime”下载安装。' -ForegroundColor DarkGray
        } finally {
            if (Test-Path $wvTemp) {
                Remove-Item -Path $wvTemp -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } else {
        Write-Host '      [!] 已跳过 WebView2 安装' -ForegroundColor Yellow
    }
}
Write-Host ''

# 3. 智能检测苹果 USB 驱动服务 (Apple Mobile Device Service)
Write-Host '[3/5] 正在检测苹果手机 USB 驱动...' -ForegroundColor White
$amds = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
if ($amds) {
    if ($amds.Status -eq 'Running') {
        Write-Host '      [√] 苹果手机 USB 驱动服务正在运行' -ForegroundColor Green
    } else {
        Write-Host '      [!] 驱动已安装但未运行，正在请求管理员权限启动服务...' -ForegroundColor Yellow
        try {
            Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList "-NoProfile -Command Start-Service 'Apple Mobile Device Service'" -Wait
            $amds = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
            if ($amds -and $amds.Status -eq 'Running') {
                Write-Host '      [√] 苹果手机 USB 驱动服务已成功启动' -ForegroundColor Green
            } else {
                Write-Host '      [!] 服务未能自动启动，请尝试右键以管理员身份运行本脚本' -ForegroundColor Yellow
            }
        } catch {
            Write-Host '      [!] 已取消管理员授权或启动失败，可能无法识别手机' -ForegroundColor Yellow
        }
    }
} else {
    Write-Host '      [!] 这台电脑尚未安装苹果手机 USB 驱动（没有它无法识别 iPhone）。' -ForegroundColor Yellow
    $choice = Read-Host '      是否立即从苹果官方下载并安装轻量 USB 驱动（无需完整 iTunes）？[回车自动安装 / 输入 N 跳过]'
    if ($choice -notmatch '^[Nn]') {
        $tempDir = Join-Path $env:TEMP 'apple_driver_setup'
        try {
            if (Test-Path $tempDir) { Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
            New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
            $setupExe = Join-Path $tempDir 'iTunes64Setup.exe'
            Write-Host '      正在从苹果官方服务器下载安装包（约 193 MB，请稍候）...' -ForegroundColor Cyan
            curl.exe -fL --retry 3 -o $setupExe 'https://www.apple.com/itunes/download/win64'
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path $setupExe)) {
                throw "下载苹果官方安装包失败（退出码 $LASTEXITCODE）"
            }
            Write-Host '      正在提取轻量 USB 驱动组件...' -ForegroundColor Cyan
            Start-Process -FilePath $setupExe -ArgumentList "/extract `"$tempDir`"" -Wait
            $msiFiles = @(Get-ChildItem -Path $tempDir -Filter '*.msi' -ErrorAction SilentlyContinue)
            if ($msiFiles.Count -eq 0) {
                $tarExe = Get-Command tar.exe -ErrorAction SilentlyContinue
                if ($tarExe) {
                    & $tarExe.Source -xf $setupExe -C $tempDir 2>$null
                    $msiFiles = @(Get-ChildItem -Path $tempDir -Filter '*.msi' -ErrorAction SilentlyContinue)
                }
            }
            $supportMsi = $msiFiles | Where-Object { $_.Name -like 'AppleApplicationSupport64*.msi' } | Select-Object -First 1
            $deviceMsi = $msiFiles | Where-Object { $_.Name -like 'AppleMobileDeviceSupport64*.msi' } | Select-Object -First 1
            if ($deviceMsi) {
                if ($supportMsi) {
                    Write-Host '      正在安装 AppleApplicationSupport64（请在弹窗点“是”）...' -ForegroundColor Cyan
                    Start-Process -FilePath 'msiexec.exe' -Verb RunAs -ArgumentList "/i `"$($supportMsi.FullName)`" /passive /norestart" -Wait
                }
                Write-Host '      正在安装 AppleMobileDeviceSupport64（请在弹窗点“是”）...' -ForegroundColor Cyan
                Start-Process -FilePath 'msiexec.exe' -Verb RunAs -ArgumentList "/i `"$($deviceMsi.FullName)`" /passive /norestart" -Wait
                Start-Sleep -Seconds 2
                $amds = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
                if ($amds -and $amds.Status -ne 'Running') {
                    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList "-NoProfile -Command Start-Service 'Apple Mobile Device Service'" -Wait
                    $amds = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
                }
                if ($amds -and $amds.Status -eq 'Running') {
                    Write-Host '      [√] 苹果手机 USB 驱动已安装并成功启动！' -ForegroundColor Green
                } else {
                    Write-Host '      [!] 驱动安装已完成，若未识别手机请重新插拔数据线' -ForegroundColor Yellow
                }
            } else {
                Write-Host '      [!] 未能自动拆出独立 MSI，正在打开苹果官方安装向导，请按提示完成安装...' -ForegroundColor Yellow
                Start-Process -FilePath $setupExe -Wait
            }
        } catch {
            Write-Host "      [!] 自动安装驱动失败: $($_.Exception.Message)" -ForegroundColor Yellow
            Write-Host '      你也可以手动安装苹果官网版 iTunes 或重启脚本再试。' -ForegroundColor DarkGray
        } finally {
            if (Test-Path $tempDir) {
                Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } else {
        Write-Host '      [!] 已跳过驱动安装（如未安装驱动，iloader 将无法识别 iPhone）' -ForegroundColor Yellow
    }
}
Write-Host ''

# 4. 检测代理软件 / TUN 虚拟网卡 / 系统代理（防 503 与 TLS 握手报错）
Write-Host '[4/5] 正在检测网络环境与 iPhone 连接...' -ForegroundColor White
$proxyProcs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessName -match 'clash|mihomo|verge|v2ray|sing-box|nekoray|hiddify'
})
$tunIps = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object {
    $_.IPAddress -like '198.18.*'
})
$inetReg = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
$sysProxyOn = ($inetReg -and $inetReg.ProxyEnable -eq 1)

if ($proxyProcs.Count -gt 0 -or $tunIps.Count -gt 0 -or $sysProxyOn) {
    Write-Host '      [!] 检测到当前电脑开启了代理 / 系统代理 / TUN 虚拟网卡！' -ForegroundColor Yellow
    Write-Host '          登录 Apple ID 时请先暂时关闭 TUN 模式与系统代理（直连可避免苹果报 503 或 TLS 错误），' -ForegroundColor Yellow
    Write-Host '          安装完成后再重新开启代理即可。' -ForegroundColor Yellow
} else {
    Write-Host '      [√] 未检测到干扰登录的代理/TUN 虚拟网卡（网络直连环境良好）' -ForegroundColor Green
}

$iphone = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
    $_.InstanceId -match 'VID_05AC&PID_12A8'
})
if ($iphone.Count -gt 0) {
    Write-Host '      [√] 已检测到通过 USB 连接的 Apple 设备（请解锁手机并点击“信任此电脑”）' -ForegroundColor Green
} else {
    Write-Host '      [!] 暂未检测到 iPhone：请用数据线连接电脑（优先插 USB-A 大口）、解锁屏幕并点“信任此电脑”' -ForegroundColor Yellow
}
Write-Host ''

# 5. 启动 iloader 并高亮选中待装 IPA
Write-Host '[5/5] 正在启动安装工具并定位新月引擎 IPA...' -ForegroundColor White
Start-Process -FilePath $iloaderExe
Start-Process -FilePath 'explorer.exe' -ArgumentList "/select,`"$ipaPath`""

Write-Host ''
Write-Host '------------------------------------------------------------' -ForegroundColor Cyan
Write-Host '已完成准备！请在弹出的 iloader 中文窗口中按 3 步操作：' -ForegroundColor Green
Write-Host '  1. 登录免费 Apple ID（介意隐私可花 2 分钟建免费小号，无需退出手机主力账号）' -ForegroundColor White
Write-Host '     · 若为国内手机号账号，必须加 +86 前缀（如 +8613812345678，不留空格）' -ForegroundColor Yellow
Write-Host '     · 在非个人/公共电脑上请取消勾选“保存凭据”' -ForegroundColor DarkGray
Write-Host '  2. 确认选中你的 iPhone，点击“导入 IPA”选中刚刚高亮的新月引擎安装包' -ForegroundColor White
Write-Host '     （如需长期免电脑自动续签，也可先点“SideStore（稳定版）”安装）' -ForegroundColor DarkGray
Write-Host '  3. 安装完成后，在 iPhone 上依次操作：' -ForegroundColor White
Write-Host '     · 设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID' -ForegroundColor White
Write-Host '     · 设置 → 隐私与安全性 → 开发者模式（开启并重启一次手机）' -ForegroundColor White
Write-Host '------------------------------------------------------------' -ForegroundColor Cyan
Write-Host '小工具菜单（可选）：' -ForegroundColor Cyan
Write-Host '  [1] 重置 Anisette 验证缓存并重启 iloader' -ForegroundColor White
Write-Host '  [2] 彻底清除本机所有 iloader 登录凭据与痕迹（借用他人/公共电脑后必做）' -ForegroundColor White
Write-Host '  [直接回车] 关闭本引导窗口（iloader 会继续保持运行）' -ForegroundColor White
$postAction = Read-Host '请输入选项并回车'
if ($postAction -eq '1') {
    Stop-Iloader
    $null = cmdkey.exe /delete:ani_state.iloader 2>&1
    $global:LASTEXITCODE = 0
    Write-Host '[√] 已清理 Anisette 验证缓存，正在重新启动 iloader...' -ForegroundColor Green
    Start-Process -FilePath $iloaderExe
    Start-Sleep -Seconds 2
} elseif ($postAction -eq '2') {
    Clear-AllIloaderTraces
    Read-Host '按回车键退出'
}
