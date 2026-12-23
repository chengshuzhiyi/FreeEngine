# SPDX-License-Identifier: GPL-3.0-or-later
# ------------------------------------------------------------
#  此为新月杀的项目组织文件，采用CMake+QT
# 2022-01-24 新建文件夹 2023-02-21 发布v0.0.1版本
# ------------------------------------------------------------

cmake_minimum_required(VERSION 3.22)

project(FreeKill VERSION 0.5.30)
add_definitions(-DFK_VERSION=\"${CMAKE_PROJECT_VERSION}\")

# 写入版本号，供启动时判断是否需要复制资源。
# 注意：CMake 的 COMMAND 不经过 shell，原来的 `echo x > fk_ver` 不会生效，
# 这里显式写文件，否则 fk_ver 会一直是旧值导致反复复制资源。
file(WRITE ${PROJECT_SOURCE_DIR}/fk_ver "${CMAKE_PROJECT_VERSION}\n")

# 最低版本约束：代码使用了 6.8+ 的 API（GuiPrivate / qt_add_shaders 等），
# 低于此版本会在编译期报大量难以定位的错误，这里提前给出明确提示。
if (WIN32 AND NOT DEFINED FK_SERVER_ONLY)
  # Windows 客户端使用同一套 Qt 私有头文件、QML 插件和运行库。
  set(REQUIRED_QT_VERSION 6.11.3 EXACT)
elseif (NOT DEFINED REQUIRED_QT_VERSION)
  set(REQUIRED_QT_VERSION "6.8")
endif()

find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS
  Network
)

# iOS 交叉编译时 Qt6LinguistTools 由宿主 Qt 提供，不保证存在；
# iOS 的翻译文件改由 distro/ios/prepare-assets.py 用宿主 lrelease 生成。
if (NOT IOS)
  set(FK_LINGUIST_COMPONENT LinguistTools)
endif()

if (NOT DEFINED FK_SERVER_ONLY)
  # Qt for iOS 的安装包不保证带 GuiPrivate 的独立 CMake 包（历史 iOS 适配也移除了它），
  # 因此 iOS 把 GuiPrivate 放进 OPTIONAL_COMPONENTS，是否真的可用由
  # src/CMakeLists.txt 校验 Qt6::GuiPrivate 目标（Spine RHI 渲染依赖它）。
  if (IOS)
    find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS
      Gui
      Qml
      Quick
      Widgets
      Multimedia
      QuickControls2
      Concurrent
      ShaderTools
      OPTIONAL_COMPONENTS GuiPrivate WebView WebSockets
    )
  else ()
    find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS
      Gui
      GuiPrivate
      Qml
      Quick
      Widgets
      Multimedia
      QuickControls2
      Concurrent
      ShaderTools
      ${FK_LINGUIST_COMPONENT}
      OPTIONAL_COMPONENTS WebView WebSockets
    )
  endif()
  if (ANDROID AND (NOT TARGET Qt6::WebView OR NOT TARGET Qt6::WebSockets))
    message(FATAL_ERROR
      "Android requires Qt WebView and WebSockets. Check the target kit with "
      "sh distro/android/qt-addons.sh check <android_arm64_v8a> before building.")
  endif()
else ()
  add_definitions(-DFK_SERVER_ONLY)
endif()

if (DEFINED RPC_DEBUG)
  add_definitions(-DRPC_DEBUG)
endif()

set(CMAKE_COLOR_DIAGNOSTICS ON)

find_package(OpenSSL)
find_package(SQLite3)

set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED True)

include_directories(include)
include_directories(include/lua)
include_directories(include/libgit2)
include_directories(src)
# 谁加的，把我Github Action搞坏了，如果是MacOS的话麻烦加if吧我现在忙着调CI没空管
include_directories(${LUA_INCLUDE_DIR})
# include_directories(${LIBGIT2_INCLUDE_DIRS})

if (${CMAKE_BUILD_TYPE}0 STREQUAL "Debug0")
  # add_compile_options(-fsanitize=address -fsanitize=undefined)
  # add_link_options(-fsanitize=address -fsanitize=undefined)
endif ()

if (DEFINED FK_USE_JEMALLOC)
  find_package(PkgConfig REQUIRED)
  pkg_check_modules (JEMALLOC jemalloc)

  pkg_search_module(JEMALLOC REQUIRED jemalloc)
  include_directories(${JEMALLOC_INCLUDE_DIRS})
endif ()

qt_add_executable(FreeKill)
link_directories(${LIBGIT2_LIBRARY_DIRS})

if (NOT DEFINED FK_SERVER_ONLY AND NOT IOS)
  qt_add_translations(FreeKill
    TS_FILES lang/zh_CN.ts
    QM_FILES_OUTPUT_VARIABLE zh_CN.qm

    TS_FILES lang/en_US.ts
    QM_FILES_OUTPUT_VARIABLE en_US.qm

    TS_FILES lang/vi_VN.ts
    QM_FILES_OUTPUT_VARIABLE vi_VN.qm
  )
endif()

add_custom_command(
  TARGET FreeKill
  POST_BUILD
  COMMENT "Generating version file fk_ver"
  COMMAND sh ${PROJECT_SOURCE_DIR}/genfkver.sh
)

if (NOT DEFINED FK_SERVER_ONLY)
  # 部署 Spine QML 模块到 build/qml/Spine（与 Qt 模块并列，供 IDE 解析 import Spine 1.0）
  # 用 ALL 自定义目标：每次构建都执行，避免 QML 文件修改后因 exe 未重链而不更新
  add_custom_target(deploy_spine_qml ALL
    COMMAND ${CMAKE_COMMAND} -E copy_directory
      "${PROJECT_SOURCE_DIR}/src/ui/spine/Spine"
      "${PROJECT_BINARY_DIR}/qml/Spine"
    COMMENT "Deploying Spine QML module to build/qml/Spine"
  )
endif ()

add_subdirectory(src)

# iOS 目标收尾配置：bundle 属性、静态音频后端、FFmpeg 框架内嵌、QML 插件引导。
# 只做目标属性与链接调整，不覆盖平台依赖选择（那部分在 src/CMakeLists.txt 的 IOS 分支）。
if (IOS AND NOT DEFINED FK_SERVER_ONLY)
  include("${PROJECT_SOURCE_DIR}/ios/FreeKillIOS.cmake")
endif()

if (DEFINED FK_TESTS)
enable_testing()
add_subdirectory(test)
endif ()
