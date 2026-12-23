# FreeKill 的 CNB 流水线

对应根目录 `.cnb.yml`，含五条流水线：`tag_push`（推标签自动发布）、
`web_trigger_build_release`（手动发布）、`web_trigger_build_windows`、
`web_trigger_build_ios`、`web_trigger_build_image`。

## 发布流程（Linux / Android）

| Stage | 脚本 | 产物 |
| --- | --- | --- |
| `build-linux` | `linux-portable/linux-build.sh` | `/root/FreeKill-linux-x86_64.tar.gz` |
| `build-android` | `android/apk-build.sh` | `/root/FreeKill-unsigned.apk` |
| `sign-apk` | `android/sign-apk.sh` | `/root/FreeKill-signed.apk` |
| `rename-package` | 内联脚本 | `FreeKill-<tag>-linux-x86_64.tar.gz`、`FreeKill-<tag>.apk` |
| `create-release` | `git:release` | Release |
| `upload-release-attachment` | `cnbcool/attachments` | 附件 |

`create-release` 使用 `overlying: true`（仅更新）。该参数默认 `false`，会先删后建 Release，导致附件丢失。

## 构建镜像

依赖全部预装在自建镜像，流水线无需下载 Qt / NDK / OpenSSL：

```
docker.cnb.cool/chenshuzhiyi/freekill/build-env:6.10.3
```

定义在 `qt-image/Dockerfile`，由 `web_trigger_build_image` 构建推送（首次 10~15 分钟）：

| 组件 | 内容 |
| --- | --- |
| 工具链 | gcc/g++、cmake、ninja、swig、pkg-config、patchelf |
| 库 | lua5.4、sqlite3、readline、openssl、libgit2 |
| Qt 6.10.3 | 桌面 + Android，含 qtbase / qtdeclarative / qtshadertools / qtmultimedia / qt5compat / qtsvg / icu / qttools / qttranslations 和 [Qt 客户端扩展](qt-addons.md) |
| Android | SDK 35、build-tools 35、NDK 27.2.12479018 |
| Android 依赖 | OpenSSL 3 + libgit2 v1.9.0（含头文件） |

Android 交叉编译时，`src/CMakeLists.txt` 从 `$FK_ANDROID_SSL_DIR/include` 与
`$FK_ANDROID_SSL_DIR/libgit2/include` 取头文件。

`icu` 缺失会运行时崩溃，`qtsvg` 缺失会丢图标。

## Linux 便携版

`linux-build.sh` 产出一个**扁平布局**的便携目录，不再使用 `usr/`：

```text
FreeEngine-linux-<arch>/
  FreeKill              # 主程序
  qt.conf               # 直接 ./FreeKill 也能找到插件/QML
  Fk/ ltk/ lua/ LunarLtk/ packages/ server/ client/ audio/ image/ fonts/ ...
  lib/                  # Qt 库、插件、QML 模块、ICU、libgit2、liblua、OpenSSL、libsoloud
  certs/
```

- 对二进制跑 `ldd`，把第三方库按 soname 收进 `lib/`
- 收录：`libgit2`、`liblua5.4`、`libsqlite3`、`libssl`/`libcrypto`、Qt6、`libsoloud`、ICU
- 排除：glibc / libstdc++ / libgcc / `libGL*` / `libvulkan*` / `libdrm*` / `libwayland-*` / `libX11` / `libxcb*`
- 主程序 RPATH 为 `$ORIGIN/lib`
- `lib/` 下所有库和插件也写入相对 RPATH，保证直接 `./FreeKill` 能运行

不使用镜像时，把 `image` 改为 `ubuntu:24.04` 并去掉 `SKIP_DEPS=1`，
会走 `install-deps.sh` + `install-qt.sh`（aqt 按需下载）。
Ubuntu 24.04 仓库的 qt6 是 6.4.2，低于要求，不能用系统包。

## 发行包流水线（Arch / deb / 便携）

新增两个手工流水线，定义在 `distro/cnb/packages.yml`：

### Arch 包

- 事件：`web_trigger_build_arch`
- amd64：`cnb:arch:amd64` + `archlinux:latest`
- arm64：`cnb:arch:arm64:v8` + `arch4edu/archlinuxarm:latest`
- 脚本：`distro/archlinux/build-package.sh`
  - 从当前工作区生成源码 tarball（含子模块），不依赖远端 tag
  - 用 `makepkg` 原生构建
- 容器内 pacman 7 需要 `DisableSandbox`（CNB 容器内核无 Landlock），
  并补建 `alpm` 下载用户；流水线已处理
- 产物：`FreeEngine-<tag>-x86_64.pkg.tar.*`、`FreeEngine-<tag>-aarch64.pkg.tar.*`

### deb + 便携包

- 事件：`web_trigger_build_deb`
- deb：`debian:trixie`，amd64 / arm64 原生
  - 脚本：`distro/debian/build-deb.sh`
  - 使用系统 Qt 6.8.2，包体较小
  - 自动补 Debian 缺的 `Qt6GuiPrivateConfig.cmake`
  - 把 FluentWinUI3 QML 模块合并进同一个 deb，不再拆第二个包
- 便携包：`ubuntu:24.04`，amd64 / arm64 原生
  - 脚本：`distro/linux-portable/linux-build.sh`
  - 使用 aqt Qt 6.10.3
  - 打包 Qt 库、Qt 插件、全部 QML 模块、ICU、liblua5.4、libgit2、OpenSSL、sqlite 等
  - 不打包 glibc、libstdc++、libGL/EGL、X11/Wayland 等底层/驱动库
- 产物：
  - `FreeEngine-<tag>-amd64.deb`
  - `FreeEngine-<tag>-arm64.deb`
  - `FreeEngine-<tag>-linux-x86_64.tar.gz`
  - `FreeEngine-<tag>-linux-aarch64.tar.gz`

两条流水线都使用 CNB 官方 arm64/v8 节点做原生构建，不使用交叉编译。

### 命名说明

- 对外发布产物统一用 `FreeEngine-*` 命名。
- 包内部仍使用 `freekill`（Arch `pkgname` / deb `Package`），因为程序内部硬编码了
  `/usr/bin/FreeKill` 和 `/usr/share/FreeKill`，改包名不影响安装路径。
- 这两条目前是独立按钮流水线；如需推 tag 时也自动打包，可把这两个事件下的 job
  追加到 `tag_push`（`include` 的数组合并规则是追加，不会覆盖原有 Android/便携流水线）。

## freekill-core（ltk / LunarLtk）

来源为 [gitee.com/notify-ctrl/freekill-core](https://gitee.com/notify-ctrl/freekill-core)，
本地用 `deploycore.sh` 同步。打包按序取：

1. `packages/freekill-core/ltk`、`packages/freekill-core/LunarLtk`
2. 仓库根的 `ltk/`、`LunarLtk/`
3. 都没有则失败

`FK_SYNC_CORE=0` 跳过同步，`FK_CORE_REPO` 改地址。

## Windows 构建

独立流水线 `web_trigger_build_windows`，跑在自托管 Windows 节点上（无 Docker）。
节点接入时标签填 `windows`。

| 组件 | 说明 |
| --- | --- |
| Git for Windows | 提供 `sh` |
| CMake | 可用 Qt 自带的 `Tools\CMake_64` |
| 7-Zip | 提供 `7z` |
| Qt 6.11.3 MinGW x64 | 使用 qtmultimedia、qt5compat、qtshadertools。3D 扩展需要 qtquick3d、qtquick3dphysics、qtquicktimeline、qtimageformats。可按需补齐同版本扩展 |
| MinGW 13.1 | 含 `bin\g++.exe` |
| OpenSSL v3 x64 | 或 MinGW 的 `opt` 目录 |

Windows 客户端只用 Qt 6.11.3。`QT_ROOT` 可指定 `mingw_64` 目录，`QT_DIR` 指定安装根目录。`MINGW_ROOT` 和 `OPENSSL_ROOT` 可覆盖配套工具路径。脚本会检查实际 DLL 版本。自托管节点如需安装新套件，请参阅 [Windows 构建与增补](qt-addons.md#windows-构建与增补)。

构建生成 `FreeEngine-v<版本>.7z` 和供客户端自动更新优先使用的 `.zip`，解压后目录为 `FreeKill-release\`。发行包只携带各目录的初始化 SQL，首次运行时按需创建数据库，手动覆盖更新也会保留已有的扩展启用状态。
发布前校验便携目录和生成的每个压缩包。缺少 Qt Quick 3D、Helpers、依赖插件或更新 ZIP 时停止发布。上传失败会让流水线报错，防止继续发布旧附件的更新清单。
同版本重新发布时，需要一并更新下载附件。更新游戏扩展包无法替换客户端内的 Qt 运行库。

本地调试：

```powershell
.\distro\win-portable\win-build.ps1              # 默认要求 3D 扩展，网页组件自动探测
.\distro\win-portable\win-build.ps1 -NoCompress  # 只组装目录
.\distro\win-portable\win-build.ps1 -QtWeb Required  # 同时要求网页组件
.\distro\win-portable\win-build.ps1 -QtAddons Off    # 本地调试，关闭扩展部署和上传
```

已有客户端可单独增补模块。详见 [Qt 扩展选择、部署和实机测试](qt-addons.md)。

## iOS 构建

iOS 适配是引擎的一等平台，**不再依赖外部补丁**。注意：iOS 必须有 macOS + Xcode，
Linux 容器（Docker）里无法完成，因此**不能放进 `docker.image` 的构建 stage**。

| 构建位置 | 适用场景 |
| --- | --- |
| GitHub Actions `macos-15`（`.github/workflows/build-ios.yml`） | 默认路径，无需自有 Mac；手动触发或推 `v*` 标签 |
| CNB `web_trigger_build_ios`（runner 标签 `macos`） | 仅当组织内有自托管 Mac 节点时可用 |
| 本地 macOS | `bash distro/ios/build-ios.sh`，见下方环境表 |

组成：

| 组成 | 位置 |
| --- | --- |
| CMake 平台分支 | `src/CMakeLists.txt` 的 `elseif (IOS)`（先于 `APPLE`） |
| 目标收尾配置 | `ios/FreeKillIOS.cmake`（bundle 属性、SoLoud 静态、FFmpeg 框架、QML 插件引导） |
| 沙盒适配 | `ios/runtime.mm`（App Bundle → `Documents/FreeKill`，保留玩家 `packages/`） |
| QML 兼容 | `ios/mark_refresh.cpp`（Qt 6.8 的 `list<var>` 刷新缺陷） |
| 依赖编译 | `distro/ios/build-deps.sh`（Lua 5.4 / OpenSSL 3 `ios64-xcrun no-shared` / libgit2 `SecureTransport`） |
| 构建打包 | `distro/ios/build-ios.sh`、`prepare-assets.py`、`package-ipa.py` |
| 流水线入口 | `distro/ios/ci-build.sh`（版本校验 + 依赖 + 构建 + 附件上传，本地与 CI 共用） |

节点环境：

| 组件 | 说明 |
| --- | --- |
| Xcode | 16.4 及以上，需含 iOS SDK |
| swig | 生成 `src/swig/freekill-wrap.cxx`（`brew install swig`）；GitHub workflow 自动安装 |
| Python 3.8+ | Xcode Command Line Tools 自带；用于依赖下载校验、资源铺设、IPA 校验与附件上传 |
| Qt 6.10.3 | `ios` 与 `macos`（宿主工具 `qsb`/`lrelease`）两套；GUI 模块 `qtmultimedia qt5compat qtshadertools qtimageformats qtwebview` |
| 静态依赖 | 首次构建由 `build-deps.sh` 生成到 `$HOME/freekill-ios-deps/prefix`，可跨次复用 |

产物 `FreeEngine-<tag>-ios-arm64.ipa` 未签名，由侧载工具重签后安装；真机部署目标 16.0，
同时支持 iPhone 与 iPad（横屏全屏）。运行期资源从 App Bundle 铺到
`Documents/FreeKill` 并切换工作目录，`packages/` 已存在时不覆盖，因此覆盖安装保留扩展包与录像。

### iOS 版及自签助手压缩包

发布时除了独立的 `FreeEngine-<tag>-ios-arm64.ipa`，`publish` job 还会额外打一个
`FreeEngine-<tag>-ios版及自签助手.zip`（同时作为 Actions Artifact
`FreeEngine-iOS-release-bundle` 与 Release 附件，失败时不阻断 IPA 发布）：

- 内置当前版本的 `安装包/FreeEngine-<tag>-ios-arm64.ipa`；
- 内置固定版本 iloader v2.4.5（SHA-256 校验）和 `双击一键启动.bat` /
  `双击清理本机登录痕迹.bat` / `bin/launch.ps1` / 使用说明；
- 用户解压后双击启动脚本即可：自动配置中文 iloader、检测 WebView2 / 苹果 USB 驱动 / 代理、
  高亮选中自带 IPA；若删除了自带 IPA，也会自动从官方 Release 获取最新版；
- 模板在 `distro/ios/selfsign/windows/`，改动后下次发布生效。


### 把 iOS 产物挂到 CNB Release（可选）

GitHub 侧构建完成后，可以复用 `distro/ios/publish-asset.py` 把 IPA 追加到 CNB 同名 Release：

1. CNB 创建访问令牌：右上角头像 → 个人设置 → 访问令牌（`https://cnb.cool/profile/token/create`），
   授权范围选到本仓库并勾选 Release / 制品的写入权限；令牌只明文显示一次。
2. GitHub 仓库 Settings → Secrets and variables → Actions 添加两个 secret：
   `CNB_TOKEN`（上一步令牌）、`CNB_REPO_SLUG`（形如 `chenshuzhiyi/fox/FreeEngine`）。
3. 触发 iOS workflow 时把 `publish_tag` 填成目标标签（如 `v0.5.30`）。

前提：**该标签的 Release 必须已存在**，本步骤只追加附件，不创建 Release。
通常是先在 CNB 推 tag 让 `tag_push` 流水线创建 Release，再跑 iOS 构建。

自检令牌与 slug 是否正确：

```sh
curl -sS -H "Authorization: Bearer $CNB_TOKEN" \
  -H "Accept: application/vnd.cnb.api+json" \
  "https://api.cnb.cool/$CNB_REPO_SLUG/-/releases?page=1&page_size=1"
```

## 依赖来源

| 依赖 | 地址 |
| --- | --- |
| `include/` 子模块 | `https://cnb.cool/chenshuzhiyi/fk_headers` |
| android_openssl | `https://cnb.cool/chenshuzhiyi/android_openssl` |
| libgit2 v1.9.0 | `https://cnb.cool/chenshuzhiyi/libgit2` |
| server-list.json | `https://cnb.cool/chenshuzhiyi/freekill-server-list` |
| Qt 6.10.3 | aqtinstall |
| Android SDK/NDK | `dl.google.com` |

三个镜像仓库为 `git push --mirror` 快照，不自动跟随上游，更新时重推：

```bash
git clone --bare <上游地址> x.git && cd x.git
git push --mirror https://cnb.cool/chenshuzhiyi/<镜像名>.git
```

地址可用 `OPENSSL_REPO`、`LIBGIT2_REPO`、`SERVER_LIST_REPO`、`SERVER_LIST_URL` 覆盖。

## APK 签名

通过 `imports` 注入 `FX_*` 变量：

```yaml
imports:
  - https://cnb.cool/chenshuzhiyi/secrets/-/blob/main/freekill-release.yml
```

未注入时 `sign-apk` 自动跳过。

## 手动触发

仓库 → **代码** → 选分支 → 右上角 **「重建发布」**：

| 输入 | 说明 |
| --- | --- |
| `RELEASE_TAG` | 必填，如 `v0.5.25`，须与 `CMakeLists.txt` 版本一致 |
| `BUILD_TARGETS` | 多选 `linux` / `android` / `arch` / `deb` / `portable`，至少一项 |
| `CREATE_RELEASE` | 打开则创建 Release 并上传附件；否则只构建，产物可在附件内查看 |

Release 描述会自动从 `CHANGELOG.md` 裁剪，不需要额外开关。Windows 用单独的「构建 Windows 包」按钮。按钮仅在分支详情页显示。

## 版本一致性

`build-version.sh` 校验 tag 与 `project(FreeKill VERSION ...)` 一致，
并在打包前核对 `fk_ver`。发版顺序：改版本号 → 提交 → 打 tag → 推送。

## GitHub Actions

`build-*.yml`、`docker-server.yml`、`sphinx.yml` 已改为仅手动触发；
`check-white-space.yml`、`run-test.yml` 仍随 push/PR 运行。

网页组件、WebSocket 和安卓授权选取文件的构建与验证见[网页和安卓文件导入](web-and-files.md)。
