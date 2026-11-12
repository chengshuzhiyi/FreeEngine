# FreeKill 的 CNB 流水线

对应根目录 `.cnb.yml`，含四条流水线：`tag_push`（推标签自动发布）、
`web_trigger_build_release`（手动发布）、`web_trigger_build_windows`、`web_trigger_build_image`。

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
| Qt 6.10.3 | 桌面 + Android，含 qtbase / qtdeclarative / qtshadertools / qtmultimedia / qt5compat / qtsvg / icu / qttools / qttranslations |
| Android | SDK 35、build-tools 35、NDK 27.2.12479018 |
| Android 依赖 | OpenSSL 3 + libgit2 v1.9.0（含头文件） |

Android 交叉编译时，`src/CMakeLists.txt` 从 `$FK_ANDROID_SSL_DIR/include` 与
`$FK_ANDROID_SSL_DIR/libgit2/include` 取头文件。

`icu` 缺失会运行时崩溃，`qtsvg` 缺失会丢图标。

## Linux 便携版

`linux-build.sh` 对二进制跑 `ldd`，把第三方库按 soname 收进 `usr/lib`：

- 收录：`libgit2`、`liblua5.4`、`libsqlite3`、`libssl`/`libcrypto`、Qt6、`libsoloud`
- 排除：glibc / libstdc++ / libgcc / `libGL*` / `libvulkan*` / `libdrm*` / `libwayland-*` / `libX11` / `libxcb*`

同时写入 RPATH `$ORIGIN/../lib`。

不使用镜像时，把 `image` 改为 `ubuntu:24.04` 并去掉 `SKIP_DEPS=1`，
会走 `install-deps.sh` + `install-qt.sh`（aqt 按需下载）。
Ubuntu 24.04 仓库的 qt6 是 6.4.2，低于要求，不能用系统包。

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
| Qt mingw_64 | 含 qtmultimedia / qt5compat / qtshadertools |
| MinGW 13.1 | 含 `bin\g++.exe` |
| OpenSSL v3 x64 | 或 MinGW 的 `opt` 目录 |

路径可用 `QT_ROOT` / `QT_DIR` / `MINGW_ROOT` / `OPENSSL_ROOT` 覆盖，脚本会自动探测常见目录。

产物 `FreeKill-v<版本>.7z`，解压得到 `FreeKill\` 目录，整体覆盖旧目录即可更新
（`freekill.client.config.json` 与存档 db 保留，包内 `*.db` 已清理）。

本地调试：

```powershell
.\distro\win-portable\win-build.ps1              # 完整构建 + 打 7z
.\distro\win-portable\win-build.ps1 -NoCompress  # 只组装目录
.\distro\win-portable\win-build.ps1 -NoDeploy    # 跳过 windeployqt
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
| `BUILD_TARGETS` | 多选 `linux` / `android`，至少一项 |
| `CREATE_RELEASE` | 打开才创建 Release 并上传附件 |

Windows 用单独的「构建 Windows 包」按钮。按钮仅在分支详情页显示。

## 版本一致性

`build-version.sh` 校验 tag 与 `project(FreeKill VERSION ...)` 一致，
并在打包前核对 `fk_ver`。发版顺序：改版本号 → 提交 → 打 tag → 推送。

## GitHub Actions

`build-*.yml`、`docker-server.yml`、`sphinx.yml` 已改为仅手动触发；
`check-white-space.yml`、`run-test.yml` 仍随 push/PR 运行。
