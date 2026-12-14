# 新月引擎的网页和安卓文件导入

## 从哪里打开

启动页左下角和大厅的“关于”页都有“网页”入口。点击大厅公告中的网页链接也能打开浏览器。支持输入完整的 HTTP、HTTPS 地址，省略协议时默认 HTTPS。可后退、前进、刷新、外部打开或关闭。浏览页面会访问对应网站，网站自身的登录状态和存储由系统网页运行时管理。没有把引擎的 Backend、Lua 或文件导入接口暴露给网页。

拓展包可在用户点击时使用以下调用。

~~~qml
import QtQuick
import QtQuick.Controls
import Fk

Button {
    text: qsTr("查看规则")
    onClicked: App.openWeb("https://example.org/")
}
~~~

[Qt WebView](https://doc.qt.io/qt-6.11/qtwebview-index.html) 用原生视图绘制，按钮和地址栏需要放在网页区域之外。Windows 使用 WebView2，Android 使用系统 WebView。Android 的网络策略可能拦截不加密的 HTTP，请优先使用 HTTPS。Linux 便携包及缺少渲染后端的安装可以用“外部打开”。独立加载 WebSurface.qml，避免未装网页模块时拖累启动。扩展可另行导入 [QtWebSockets](https://doc.qt.io/qt-6/qtwebsockets-index.html) 做双向实时通信。普通 HTTP 请求已有 QML XMLHttpRequest。模型服务的密钥应只留在受控的服务端进程里。

## Android 选取和保存

在背景、立绘、音乐、录像的“浏览”按钮上选择来源。“文件 / 下载”用通用类型请求，避免部分应用把录像、聊天附件标成未知类型而变灰。“相册”“音乐”或“其他应用”会按用途请求能提供内容的应用。聊天附件若还在其他应用的私有空间，需要先在该应用里保存到下载目录或相册。皮肤有配套图集和贴图时请用“选择皮肤文件夹”，选择包含骨骼的子目录。

按 [Android 文档授权机制](https://developer.android.com/training/data-storage/shared/documents-files?hl=en) 使用 ACTION_OPEN_DOCUMENT、ACTION_GET_CONTENT 和 ACTION_OPEN_DOCUMENT_TREE。选定文件或目录就是授权，不需要给新月引擎访问全部照片、音频或整个存储的权限。不会自动遍历聊天记录，系统禁止选取的其他应用私有目录仍受限制。取消或读取失败时保留原选择。

| 用途 | 类型 | 副本 |
| --- | --- | --- |
| 大厅背景、立绘 | JPG、JPEG、PNG、WebP | 应用私有 files，每次 64 MiB |
| 房间背景 | 同上，另加 GIF、MP4 | 应用私有 files，每次 512 MiB |
| 背景音乐 | MP3、OGG、WAV、M4A、FLAC、AAC | 应用私有 files，每次 64 MiB，实际解码取决于设备 |
| 本地录像 | .fk.rep | 缓存，每次 64 MiB |
| 皮肤调试 | SKEL、JSON、ATLAS 和纹理 | 缓存，单文件 64 MiB，目录合计 512 MiB，最多 512 个条目 |

后台通过 ContentResolver 读取授权流，不依赖提供者的实际文件路径。媒体每个设置保留最近两次选择，源文件不会被删除。缓存可被系统回收。皮肤调试器的手动选择和目录功能可用，可选的 SkinInspector 自动分析需要独立的原生插件。

## 构建和验证

- Windows 便携版采用 Qt 6.11.3 MinGW x64、MinGW 13.1、Python 3 和 WebView2 Runtime。给同一套 SDK 加装 qtwebview 和 qtwebsockets。已有桌面版可用下方脚本补齐。原版 MinGW SDK 缺少 WebView2 插件，脚本从 [对应 Qt 源码](https://download.qt.io/archive/qt/6.11/6.11.3/submodules/qtwebview-everywhere-src-6.11.3.zip) 和 [Microsoft WebView2 SDK](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.2903.40) 按固定 SHA-256 构建并附带声明文件。编译时需要匹配的私有头文件。脚本按套件实际版本校验依赖。默认清理临时构建目录，可用 `-Cache` 指定需保留的缓存目录，校验通过的下载可离线复用。Qt WebEngine 的 [平台限制](https://doc.qt.io/qt-6.11/qtwebengine-platform-notes.html) 包括 MinGW。
- Android arm64 使用 Qt 6.10.3。CNB 构建前会自动核对目标 Qt 套件，旧镜像会用 aqt 补齐同版 Web、3D 等扩展。可在 CNB 的“维护”中运行“构建 CI 镜像”，把扩展预装进 build-env，避免每次发布重复下载。仅替换 QML 无法给旧 APK 增加授权接口。已使用独立核心包的客户端还应同步更新 freekill-core。纯服务端构建无需 Qt WebView。

### Android 构建排查

在 FreeEngine 仓库根目录运行。check 只检查文件，ensure 会使用 [aqt 的增补模式](https://aqtinstall.readthedocs.io/en/latest/cli.html#install-qt-command) 下载缺少的模块。ensure 适用于有写权限的 Linux 构建环境，要求现有的同版本基础套件完整。安装位置示例为 /opt/Qt/6.10.3/android_arm64_v8a。

```sh
export QT_ROOT_DIR=/opt/Qt/6.10.3/android_arm64_v8a
sh distro/android/qt-addons.sh check "$QT_ROOT_DIR"
sh distro/android/qt-addons.sh ensure "$QT_ROOT_DIR"
sh distro/android/qt-addons.sh apk build/android-build/build/outputs/apk/release/android-build-release-unsigned.apk
```

Gradle 显示 `BUILD SUCCESSFUL` 时，最终 APK 检查仍有可能失败。若 check 已通过而 apk 报缺库，请检查 androiddeployqt 的输出和 QML 扫描路径，确认打包阶段能扫描 test/web/main.qml 和 test/qt-addons/main.qml。签名前应确保 APK 内包含 arm64-v8a 对应的运行库和插件。

3D 模型导入还需要 Assimp 插件。Android 客户端通过 [QT_ANDROID_EXTRA_PLUGINS](https://doc.qt.io/qt-6.10/cmake-target-property-qt-android-extra-plugins.html) 显式部署目标 Qt 的 `plugins/assetimporters` 目录。若 APK 仍缺少 `libplugins_assetimporters_assimp_arm64-v8a.so`，先看 CMake 日志中 `Android Qt 3D importers (Assimp)` 指向的目录，再检查 `build/android-build/libs/arm64-v8a/`。若此处已有文件，继续排查 Gradle 打包配置。

### Windows 网页测试和安卓文件导入测试

Windows 的网页测试在临时目录启动客户端，使用回环地址检查 HTML、JavaScript、WebSocket 收发。带第二个参数时会加载指定的 Fk 和 LunarLtk，验证入口、地址过滤和文件授权回调。安卓纯 Java 测试可在 Java 11 以上执行。

~~~powershell
# 在 FreeEngine 仓库根目录运行
$client = 'D:\FreeKill-release0529'
.\distro\win-portable\deploy-web.ps1 -QtRoot $env:QT_ROOT -TargetDir $client -Mode Required
python .\test\web\run.py "$client\FreeKill.exe"
python .\test\web\run.py "$client\FreeKill.exe" "$client\packages\freekill-core"
javac -encoding UTF-8 -d build/import-test android/src/org/notify/FreeKill/ImportFiles.java test/android/ImportFilesTest.java
java -cp build/import-test org.notify.FreeKill.ImportFilesTest
~~~

真机验收时分别选下载的录像、聊天软件另存的图片、相册视频和音乐。测试取消、拒绝、错误格式、换图和再次冷启动。检查导入后删除或移动原文件仍能播放已保存的媒体。用配套皮肤目录确认贴图路径。打开 HTTPS 网页并测试后退、关闭与切回游戏。
