# SPDX-License-Identifier: GPL-3.0-or-later
# ------------------------------------------------------------
#  iOS 目标收尾配置
#
#  由顶层 CMakeLists.txt 在 IOS 且非 FK_SERVER_ONLY 时 include。
#  这里只做"目标属性 + 额外源码 + 链接 + QML 插件引导"，
#  平台依赖（Lua/OpenSSL/libgit2）的选择在 src/CMakeLists.txt 的 IOS 分支。
#
#  依赖环境：
#    FK_IOS_DEPS          build-deps.sh 产出的静态依赖前缀（含 include/ 与 lib/）
#    FK_IOS_QML_BOOTSTRAP 可选，gen-import-bootstrap.py 生成的引导 QML
# ------------------------------------------------------------

find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS Svg)

# miniaudio 后端在 iOS 上要调用 AVAudioSession（Objective-C 运行时），
# 必须按 OBJCXX 编译，否则链接期符号缺失。
enable_language(OBJCXX)
set_source_files_properties(
  "${PROJECT_SOURCE_DIR}/thirdparty/soloud/src/backend/miniaudio/soloud_miniaudio.cpp"
  TARGET_DIRECTORY soloud PROPERTIES LANGUAGE OBJCXX)
set_property(TARGET soloud PROPERTY OBJCXX_STANDARD 17)

if (NOT DEFINED FK_IOS_BUNDLE_ID)
  set(FK_IOS_BUNDLE_ID "org.notify.FreeKill.ios")
endif()
if (CMAKE_OSX_SYSROOT MATCHES "iphonesimulator")
  set(FK_IOS_SUPPORTED_PLATFORMS "iphonesimulator")
else ()
  set(FK_IOS_SUPPORTED_PLATFORMS "iphoneos")
endif()

set_target_properties(FreeKill PROPERTIES
  MACOSX_BUNDLE TRUE
  MACOSX_BUNDLE_GUI_IDENTIFIER "${FK_IOS_BUNDLE_ID}"
  MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}"
  MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
  MACOSX_BUNDLE_INFO_PLIST "${PROJECT_SOURCE_DIR}/ios/Info.plist.in"
  XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
  XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS "${FK_IOS_SUPPORTED_PLATFORMS}"
  XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO"
  XCODE_ATTRIBUTE_ENABLE_BITCODE "NO"
)

# 平台适配源码：沙盒资源铺设（runtime.mm）与 QML 兼容拦截（mark_refresh.cpp）
target_sources(libFreeKill PRIVATE
  "${PROJECT_SOURCE_DIR}/ios/runtime.mm"
  "${PROJECT_SOURCE_DIR}/ios/mark_refresh.cpp")
set_source_files_properties("${PROJECT_SOURCE_DIR}/ios/runtime.mm" PROPERTIES
  SKIP_PRECOMPILE_HEADERS ON)
# 交叉编译时 OpenSSL / libgit2 的头文件必须来自目标前缀，不能命中宿主头
target_include_directories(libFreeKill BEFORE PRIVATE "${FK_IOS_DEPS}/include")
target_include_directories(libFreeKill PRIVATE "${PROJECT_SOURCE_DIR}/ios")
target_link_libraries(libFreeKill PRIVATE
  "-framework Foundation" "-framework Security" "-framework CoreFoundation"
  iconv z)

# SoLoud 的 miniaudio 后端在 iOS 上依赖 AVFoundation 的音频会话
target_link_libraries(soloud PRIVATE
  "-framework AudioToolbox" "-framework CoreAudio" "-framework CoreFoundation"
  "-framework AVFoundation")

# iOS 是静态 Qt：运行时 QML import 的模块必须显式链接插件。
# 引导文件由 distro/ios/gen-import-bootstrap.py 扫描 Fk/LunarLtk/ltk 的 import 生成，
# 构建脚本用 FK_IOS_QML_BOOTSTRAP 传入；缺省使用仓库内基线版本。
if (DEFINED FK_IOS_QML_BOOTSTRAP)
  set(FK_IOS_BOOTSTRAP_FILE "${FK_IOS_QML_BOOTSTRAP}")
else ()
  set(FK_IOS_BOOTSTRAP_FILE "${PROJECT_SOURCE_DIR}/ios/ImportBootstrap.qml")
endif()
set_source_files_properties("${FK_IOS_BOOTSTRAP_FILE}" PROPERTIES
  QT_RESOURCE_ALIAS "ImportBootstrap.qml")
qt_add_qml_module(FreeKill
  URI FreeKillIOSBootstrap
  VERSION 1.0
  QML_FILES "${FK_IOS_BOOTSTRAP_FILE}"
)

target_link_libraries(FreeKill PRIVATE Qt6::Svg)

# Qt Multimedia 在 iOS 上自带 5 个 FFmpeg 动态框架，必须内嵌进 bundle。
# 构建期不签名（CODE_SIGNING_ALLOWED=NO），由侧载端递归重签。
set(QT_NO_FFMPEG_XCODE_EMBED_FRAMEWORKS_CODE_SIGN_ON_COPY ON)
qt_add_ios_ffmpeg_libraries(FreeKill)

set_source_files_properties("${PROJECT_SOURCE_DIR}/image/icon.png" PROPERTIES
  MACOSX_PACKAGE_LOCATION ".")
target_sources(FreeKill PRIVATE "${PROJECT_SOURCE_DIR}/image/icon.png")

# AppIcon 资源目录由 distro/ios/build-ios.sh 从 image/icon.png 生成，
# 交由 Xcode 的 actool 编译成 Assets.car；这是 iOS 13+ 显示桌面图标的正规方式。
if (DEFINED FK_IOS_ASSET_CATALOG AND EXISTS "${FK_IOS_ASSET_CATALOG}")
  target_sources(FreeKill PRIVATE "${FK_IOS_ASSET_CATALOG}")
  set_source_files_properties("${FK_IOS_ASSET_CATALOG}" PROPERTIES
    MACOSX_PACKAGE_LOCATION "Resources")
  set_target_properties(FreeKill PROPERTIES
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME "AppIcon")
endif()
