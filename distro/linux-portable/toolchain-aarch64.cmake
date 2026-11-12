# aarch64 交叉编译工具链（在 amd64 构建机上编出 arm64 便携包）
#
# 用法：
#   FK_TOOLCHAIN_FILE=distro/linux-portable/toolchain-aarch64.cmake \
#   FK_SYSROOT_LIB=/usr/lib/aarch64-linux-gnu \
#   QT_ROOT_DIR=/opt/Qt-arm64/6.10.3/gcc_arm64 \
#   FK_ARCH=aarch64 sh distro/linux-portable/linux-build.sh

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)

set(CMAKE_C_COMPILER aarch64-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER aarch64-linux-gnu-g++)

# 多架构布局：库在 /usr/lib/aarch64-linux-gnu，
# 头文件在 /usr/include（架构无关）与 /usr/include/aarch64-linux-gnu（架构相关）
set(FK_TARGET_TRIPLE aarch64-linux-gnu)
set(FK_TARGET_LIB "/usr/lib/${FK_TARGET_TRIPLE}")
set(FK_TARGET_INC "/usr/include")
set(FK_TARGET_ARCH_INC "/usr/include/${FK_TARGET_TRIPLE}")

# find_library 优先在 /usr/lib/${CMAKE_LIBRARY_ARCHITECTURE} 下搜索，
# 该变量必须在任何 find_package 之前设置，否则会命中宿主的 x86_64 库。
set(CMAKE_LIBRARY_ARCHITECTURE "${FK_TARGET_TRIPLE}")
set(CMAKE_PREFIX_PATH "${FK_TARGET_LIB};${FK_TARGET_INC}")

# arm64 版 Qt：由 Dockerfile 装在 /opt/Qt-arm64
if (NOT DEFINED FK_QT_ARM64_ROOT)
  file(GLOB FK_QT_CANDIDATES "/opt/Qt-arm64/*/gcc_arm64")
  if (FK_QT_CANDIDATES)
    list(GET FK_QT_CANDIDATES 0 FK_QT_ARM64_ROOT)
  endif ()
endif ()
set(CMAKE_PREFIX_PATH "${FK_QT_ARM64_ROOT};${CMAKE_PREFIX_PATH}")

# CMAKE_FIND_ROOT_PATH 必须是 sysroot 根（用 / 表示复用宿主机文件系统），
# 不能放 /usr/lib/aarch64-linux-gnu：那会被再次拼接成 .../usr/lib/aarch64-linux-gnu/usr/lib/...
set(CMAKE_FIND_ROOT_PATH /)

# 程序（moc/rcc 等宿主工具）从宿主找；头文件与库复用宿主文件系统，
# 但通过 CMAKE_LIBRARY_ARCHITECTURE 保证库命中 aarch64 目录。
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)

# Qt 的 moc/rcc/uic 是宿主二进制，交叉编译时必须指向宿主机 Qt
if (DEFINED ENV{QT_HOST_PATH} AND NOT "$ENV{QT_HOST_PATH}" STREQUAL "")
  set(QT_HOST_PATH "$ENV{QT_HOST_PATH}" CACHE PATH "")
else ()
  file(GLOB FK_QT_HOST_CANDIDATES "/opt/Qt/*/gcc_64")
  if (FK_QT_HOST_CANDIDATES)
    list(GET FK_QT_HOST_CANDIDATES 0 FK_QT_HOST_ROOT)
    set(QT_HOST_PATH "${FK_QT_HOST_ROOT}" CACHE PATH "")
  endif ()
endif ()

# 架构相关头文件（openssl/opensslconf.h 等）在 /usr/include/aarch64-linux-gnu，
# 交叉编译器默认不会搜索该目录，必须显式加入。
set(CMAKE_C_FLAGS_INIT   "-I${FK_TARGET_ARCH_INC}")
set(CMAKE_CXX_FLAGS_INIT "-I${FK_TARGET_ARCH_INC}")

# 链接时仅按目标架构库解析依赖
set(CMAKE_EXE_LINKER_FLAGS_INIT "-Wl,-rpath-link,${FK_TARGET_LIB}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "-Wl,-rpath-link,${FK_TARGET_LIB}")

# OpenGL：Qt6Gui 依赖 WrapOpenGL，交叉编译下 FindOpenGL 不会自动定位
set(OPENGL_opengl_LIBRARY "${FK_TARGET_LIB}/libOpenGL.so" CACHE FILEPATH "" FORCE)
set(OPENGL_glx_LIBRARY    "${FK_TARGET_LIB}/libGLX.so"    CACHE FILEPATH "" FORCE)
set(OPENGL_egl_LIBRARY    "${FK_TARGET_LIB}/libEGL.so"    CACHE FILEPATH "" FORCE)
set(OPENGL_GLX_LIBRARY    "${FK_TARGET_LIB}/libGLX.so"    CACHE FILEPATH "" FORCE)
set(OPENGL_gl_LIBRARY     "${FK_TARGET_LIB}/libGL.so"     CACHE FILEPATH "" FORCE)
set(OPENGL_INCLUDE_DIR    "${FK_TARGET_INC}"             CACHE PATH     "" FORCE)
set(OPENGL_GL_PREFERENCE GLVND)

# 其余易踩坑的 find_package：直接给出目标架构路径，均为默认找宿主的那几项
set(XKB_INCLUDE_DIR        "${FK_TARGET_INC}"                   CACHE PATH   "" FORCE)
set(Fontconfig_INCLUDE_DIR "${FK_TARGET_INC}"                   CACHE PATH   "" FORCE)
set(FREETYPE_INCLUDE_DIRS  "${FK_TARGET_INC}/freetype2"         CACHE PATH   "" FORCE)
set(OPENSSL_INCLUDE_DIR    "${FK_TARGET_INC}"                   CACHE PATH   "" FORCE)
set(SQLite3_INCLUDE_DIR    "${FK_TARGET_INC}"                   CACHE PATH   "" FORCE)

# 所有必需库缺失时立刻报错，避免拖到链接阶段才暴露
foreach (fk_chk
    "${OPENGL_opengl_LIBRARY}" "${OPENGL_glx_LIBRARY}"
    "${FK_TARGET_INC}/GL/gl.h"
    "${FK_TARGET_LIB}/libxkbcommon.so"
    "${FK_TARGET_LIB}/libfontconfig.so"
    "${FK_TARGET_LIB}/libfreetype.so"
    "${FK_TARGET_LIB}/libssl.so"
    "${FK_TARGET_LIB}/libsqlite3.so"
    "${FK_TARGET_LIB}/libgit2.so"
    "${FK_TARGET_LIB}/liblua5.4.so"
    "${FK_TARGET_LIB}/libreadline.so")
  if (NOT EXISTS "${fk_chk}")
    message(FATAL_ERROR "交叉编译缺少依赖：${fk_chk}")
  endif ()
endforeach ()
