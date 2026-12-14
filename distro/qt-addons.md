# 新月引擎的 Qt 客户端扩展

这些模块由 FreeEngine 随客户端分发。拓展包可以直接在自己的 QML 文件中导入。现有大厅、房间和对局逻辑保持原样。客户端优先读取 `packages/freekill-core/Fk`，也支持内置的 `Fk`，两者共用同一个 Qt 运行目录。只更新 Lua 拓展包无法安装这些原生库。

## 选择依据

新月的界面以 Qt Quick 为主，已有 Shapes、Effects、Qt5Compat.GraphicalEffects、Multimedia、Spine 及常规 SVG 图片支持。原 Windows 0.5.29 目录只有 `Qt6Quick3DUtils.dll`，缺少 `View3D`、渲染器和 QML 插件。以下功能可以在独立组件中按需加载。

| 导入或插件 | 可用于 | 取舍 |
| --- | --- | --- |
| [QtQuick3D](https://doc.qt.io/qt-6.11/qtquick3d-index.html) | 3D 棋盘、棋子、模型预览 | `View3D` 能嵌进原有 2D 界面。大场景控制视口大小、阴影和抗锯齿开销 |
| [QtQuick3D.AssetUtils](https://doc.qt.io/qt-6.11/qml-qtquick3d-assetutils-runtimeloader.html) | 用 `RuntimeLoader` 加载 glTF 2.0、GLB 和 OBJ | 需要 Assimp 导入插件。优先随包提供已验证的本地模型，限制网格和贴图大小 |
| [QtQuick3D.Helpers](https://doc.qt.io/qt-6.11/qml-qtquick3d-helpers-orbitcameracontroller.html) 和 QtQuick3D.Effects | 环绕相机、后处理 | 仅在展示窗口启用，避免全局增加绘制成本 |
| [QtQuick3D.Physics](https://doc.qt.io/qt-6.11/qtquick3dphysics-index.html) | 碰撞、骰子和筹码落地 | 联机时仍由服务端确定结果，客户端模拟只负责表现 |
| [QtQuick3D.Particles3D](https://doc.qt.io/qt-6.11/qtquick3d-particles3d-qmlmodule.html) 和 [QtQuick.Particles](https://doc.qt.io/qt-6.11/qtquick-particles-qmlmodule.html) | 3D 环境粒子、2D 卡牌和技能特效 | 限制粒子数，在界面不可见时暂停发射 |
| [QtQuick.Timeline](https://doc.qt.io/qt-6.11/qtquicktimeline-index.html) | 多属性关键帧、技能分段演出 | 同时满足模型导入库的依赖 |
| [QtQuick.VectorImage](https://doc.qt.io/qt-6.11/qml-qtquick-vectorimage-vectorimage.html) | 可缩放的 SVG 图标、地图和标记 | Qt 6.8 起可用，保留普通 Image 作为兼容方案 |
| [WebP 图片插件](https://doc.qt.io/qt-6.11/qtimageformats-index.html) | 透明贴图、卡图、缩略图 | 直接使用 `Image { source: "glow.webp" }`，无需额外 import |

旧 Qt 3D 从 [Qt 6.8 开始弃用](https://doc.qt.io/qt-6/whatsnew68.html#deprecated-modules)。本次没有增加第二套 3D 接口。网页与网络模块见[网页和安卓文件导入](web-and-files.md)。XR、WebEngine、Graphs、空间音频和 Lottie 缺少当前必须使用它们的场景，暂不作为发布依赖。Windows 增量仅选用 Qt Image Formats 的 WebP 解码插件。

## 拓展包接入

将下面的内容保存为独立的 `Token3D.qml`，便可显示一个带光照的棋子。使用外部模型时，另加 `import QtQuick3D.AssetUtils`，把 `Model` 换为 `RuntimeLoader { source: "token.glb" }`，按模型单位调整相机。

```qml
import QtQuick
import QtQuick3D

View3D {
    PerspectiveCamera { z: 280 }
    DirectionalLight { eulerRotation: Qt.vector3d(-35, -25, 0) }
    Model {
        source: "#Cylinder"
        eulerRotation.x: 24
        scale: Qt.vector3d(1, 0.22, 1)
        materials: PrincipledMaterial { baseColor: "#4dbed6" }
    }
}
```

旧客户端可能没有扩展，Qt Quick 的纯软件渲染也[不支持 3D](https://doc.qt.io/qt-6.11/qtquick3d-requirements.html)。在外层组件用文件路径延迟加载，避免整个大厅或房间因一次顶层 import 失败而无法打开。以下示例始终保留 2D 占位。

```qml
import QtQuick

Item {
    width: 200
    height: 200
    Rectangle {
        anchors.centerIn: parent
        width: 72
        height: 40
        radius: 20
        color: "#4dbed6"
        visible: token.status !== Loader.Ready
    }
    Loader {
        id: token
        anchors.fill: parent
        active: visible && GraphicsInfo.api !== GraphicsInfo.Software
        source: "Token3D.qml"
    }
}
```

## Windows 构建与增补

Windows 客户端的 CMake 配置、本地编译、CNB 和 GitHub 备用流程统一使用 **Qt 6.11.3 MinGW x64**。脚本检查实际 DLL 版本。基于其他版本编译的旧客户端请更新完整便携包，不能混用不同版本的 Qt 插件。只有 `Qt6Quick3DUtils.dll` 的客户端仍然无法导入 `QtQuick3D`。

可以通过 Qt Maintenance Tool 安装 SDK，也可用下方命令安装到一个**尚不存在**的目录。安装脚本从 [Qt 6.11.3 MinGW 组件库](https://download.qt.io/online/qtsdkrepository/windows_x86/desktop/qt6_6113/qt6_6113_mingw/) 和 Qt 工具仓库下载组件，逐个核对 SHA-256。需要 7-Zip。已有完整套件可以直接设置 `QT_ROOT`，无需重复安装。

```powershell
.\distro\win-portable\deploy-qt-addons.ps1 -InstallSdk 'D:\Qt-FreeKill' -SevenZip 7z
$env:QT_ROOT = 'D:\Qt-FreeKill\6.11.3\mingw_64'
```

已有 SDK 需要 qtmultimedia、qt5compat、qtshadertools。网页功能还使用 qtwebview、qtwebsockets。若官方 6.11.3 套件缺少 qtquick3d、qtquick3dphysics、qtquicktimeline 或 qtimageformats，`Required` 模式可借助 7-Zip 在独立临时目录补齐对应模块，完成后清理，原 SDK 保持不变。离线构建前请先装全模块。

如需给同版本的已有客户端增补运行库，请先退出目标程序，在 FreeEngine 仓库根目录执行以下命令。完整 SDK 可省略 `-SevenZip`。

```powershell
$client = 'D:\FreeKill-release'
.\distro\win-portable\deploy-qt-addons.ps1 -QtRoot $env:QT_ROOT -TargetDir $client -SevenZip 7z
.\distro\win-portable\deploy-qt-addons.ps1 -Verify -TargetDir $client
.\test\qt-addons\run.ps1 -ClientDir $client
```

增补脚本用 Qt 的 `qmlimportscanner` 解析客户端及已安装扩展包的 QML，跳过 Qt 运行库目录 `qml\`。`test/qt-addons/main.qml` 声明发行后安装的扩展包也需要的模块。[windeployqt](https://doc.qt.io/qt-6.11/windows-deployment.html) 解析传递依赖，脚本补充网格等模块资源并核对插件。只复制缺少的文件，遇到同名文件内容冲突时在复制前中止。

`distro/win-portable/win-build.ps1` 与 CNB Windows 发布默认使用 `-QtAddons Required -QtWeb Auto`。上传前校验 ZIP 和 7z 中的运行库、QML 和插件路径、大小及压缩包完整性。`-QtAddons Auto` 和 `Off` 仅用于本地调试，跳过上传。本地 `build.ps1` 保留 Auto 默认值。纯服务端构建不部署客户端扩展。

测试脚本让目标程序从临时目录打开示例，独立生成日志和包数据库。自动模式校验 glTF 加载、物理碰撞、关键帧、WebP、SVG 和画面中央的模型像素，随后卸载最后一个 3D 视图，检查退出时的资源清理。预览模式支持拖动和滚轮。可用进程环境变量 `QSG_RHI_BACKEND` 切换 `d3d11` 和 `opengl` 复测。

## 其他平台与发布

- Linux 便携包和 Android arm64 的 Qt 6.10.3 构建镜像已加入相同 SDK 模块。旧 Android 构建镜像会在编译前补装缺失扩展，建议重建镜像以便复用。详见[安卓构建排查](web-and-files.md#android-构建排查)。Linux 原生和交叉打包都会带上 `assetimporters`。Android 使用 [Qt 的 QML 根目录扫描](https://doc.qt.io/qt-6.10/cmake-target-property-qt-qml-root-path.html) 并核对 APK 内的插件名。发行版自行管理的系统 Qt 包须单独核对可用模块。
- Qt Quick 3D、Quick 3D Physics、Quick Timeline 的官方模块页面列有商业许可和 GPLv3 选项。发布时请按选用的许可准备相应源代码、许可文本和第三方声明，包括 Assimp、PhysX、libwebp。可从 [Qt 源码归档](https://download.qt.io/archive/qt/6.11/6.11.3/submodules/) 获取同版本源码，SDK 的 `sbom` 目录列出了组件信息。
