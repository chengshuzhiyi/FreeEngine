# SPDX-License-Identifier: GPL-3.0-or-later
# ------------------------------------------------------------
#  此为新月杀的项目组织文件，采用CMake+QT
# 2022-01-24 新建文件夹 2023-02-21 发布v0.0.1版本
# ------------------------------------------------------------

cmake_minimum_required(VERSION 3.22)

project(FreeKill VERSION 0.5.29)
add_definitions(-DFK_VERSION=\"${CMAKE_PROJECT_VERSION}\")

# 构建标识：版本号 + 提交短哈希（取不到 git 时用配置时间）。
# 同一版本重新打包时版本号不变，若只比版本号，安卓覆盖安装会沿用旧的 assets
# （qm 翻译、内置扩展包等都不会更新），因此用唯一的构建标识判断。
set(FK_BUILD_COMMIT "")
if (DEFINED ENV{CNB_COMMIT} AND NOT "$ENV{CNB_COMMIT}" STREQUAL "")
  string(SUBSTRING "$ENV{CNB_COMMIT}" 0 8 FK_BUILD_COMMIT)
else()
  execute_process(
    COMMAND git rev-parse --short=8 HEAD
    WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
    OUTPUT_VARIABLE FK_BUILD_COMMIT
    OUTPUT_STRIP_TRAILING_WHITESPACE
    ERROR_QUIET)
endif()
if ("${FK_BUILD_COMMIT}" STREQUAL "")
  string(TIMESTAMP FK_BUILD_COMMIT "%Y%m%d%H%M%S")
endif()
set(FK_BUILD_ID "${CMAKE_PROJECT_VERSION}-${FK_BUILD_COMMIT}")
add_definitions(-DFK_BUILD_ID=\"${FK_BUILD_ID}\")

# 最低版本约束：代码使用了 6.8+ 的 API（GuiPrivate / qt_add_shaders 等），
# 低于此版本会在编译期报大量难以定位的错误，这里提前给出明确提示。
if (NOT DEFINED REQUIRED_QT_VERSION)
  set(REQUIRED_QT_VERSION "6.8")
endif()

find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS
  Network
)

if (NOT DEFINED FK_SERVER_ONLY)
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
    LinguistTools
  )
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

if (NOT DEFINED FK_SERVER_ONLY)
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
  COMMAND echo ${FK_BUILD_ID} > ${PROJECT_SOURCE_DIR}/fk_ver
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

if (DEFINED FK_TESTS)
enable_testing()
add_subdirectory(test)
endif ()