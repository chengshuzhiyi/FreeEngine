# ============================================================
#  FreeKill 构建环境镜像（Linux 桌面端 + Android 共用基础）
#
#  目的：把「apt 依赖 + Qt 6.10.3 + Android SDK/NDK」预装进镜像，
#        避免每次流水线重复下载（Qt 约 1GB、NDK 约 3GB）。
#
#  构建：
#    docker build -f distro/qt-image/Dockerfile -t fk-build:latest .
#
#  推送到 CNB 制品库：
#    docker login docker.cnb.cool -u cnb -p $CNB_TOKEN
#    docker tag fk-build:la test docker.cnb.cool/chenshuzhiyi/freekill-qt:6.10.3
#    docker push docker.cnb.cool/chenshuzhiyi/freekill-qt:6.10.3
# ============================================================
FROM ubuntu:24.04

# tzdata 在容器内会因 /etc/localtime 是挂载点而配置失败，
# 提前用 dpkg-divert 让它的 postinst 直接返回成功。
ARG QT_VERSION=6.10.3
ARG QT_CLIENT_MODULES="qtmultimedia qt5compat qtshadertools qtquick3d qtquick3dphysics qtquicktimeline qtimageformats qtwebsockets"
ARG NDK_VERSION=27.2.12479018

# 架构相关名称，由 TARGETARCH 推导（buildx 多架构构建时自动注入 amd64/arm64）
#   QT_KIT       aqt kit 名：gcc_64 / gcc_arm64
#   NDK_HOST_TAG NDK 预编译目录：linux-x86_64 / linux-aarch64
ARG TARGETARCH
ARG QT_KIT=gcc_64
ARG NDK_HOST_TAG=linux-x86_64

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=UTC \
    NEEDRESTART_MODE=a \
    QT_VERSION=${QT_VERSION} \
    QT_ROOT_DIR=/opt/Qt/${QT_VERSION}/${QT_KIT} \
    QT_HOST_PATH=/opt/Qt/${QT_VERSION}/${QT_KIT} \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    ANDROID_NDK_ROOT=/opt/android-sdk/ndk/${NDK_VERSION} \
    NDK_VERSION=${NDK_VERSION} \
    PATH=/opt/Qt/${QT_VERSION}/${QT_KIT}/bin:/opt/android-sdk/platform-tools:/opt/android-sdk/cmdline-tools/latest/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# ---------- 1. 系统依赖 ----------
RUN echo '#!/bin/sh\nexit 0' > /usr/sbin/policy-rc.d \
    && chmod +x /usr/sbin/policy-rc.d \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates curl wget file git unzip zip xz-utils \
        python3 python3-pip python3-venv \
        build-essential cmake ninja-build swig pkg-config binutils patchelf \
        liblua5.4-dev libsqlite3-dev libreadline-dev libssl-dev libgit2-dev \
        openjdk-17-jdk-headless \
    && rm -rf /var/lib/apt/lists/*

# ---------- 1b. Qt Gui 的图形/X11 依赖 ----------
# Qt6GuiPrivate 的 CMake 配置会 find_package(XKB 0.9.0)，
# 缺 libxkbcommon-dev 时 Qt6GuiPrivate_FOUND=FALSE，configure 直接失败：
#   Qt6GuiPrivate could not be found because dependency XKB could not be found
# XCB 系列是 Qt Gui/Platform 组件的 find_package 依赖，缺一不可。
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libgl1-mesa-dev libglx-mesa0 libegl1 libvulkan1 libvulkan-dev \
        libxkbcommon-dev libxkbcommon-x11-dev \
        libx11-xcb-dev libxcb1-dev libxcb-icccm4-dev libxcb-image0-dev \
        libxcb-keysyms1-dev libxcb-randr0-dev libxcb-render-util0-dev \
        libxcb-shape0-dev libxcb-sync-dev libxcb-xfixes0-dev \
        libxcb-xinerama0-dev libxcb-xkb-dev libxcb-shm0-dev \
        libxcb-util-dev libxcb-cursor-dev \
        libfontconfig1-dev libfreetype-dev \
    && rm -rf /var/lib/apt/lists/*

# ---------- 1c. Qt 自带工具的运行时依赖 ----------
# qmlimportscanner / lrelease / moc 等是 Qt 预编译二进制，
# 缺少运行时库会在 cmake 配置阶段报：
#   qmlimportscanner: error while loading shared libraries: libglib-2.0.so.0
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libglib2.0-0t64 \
        libdbus-1-3 libexpat1 libzstd1 libpcre2-16-0 \
        libgraphite2-3 libharfbuzz0b libpng16-16t64 libjpeg-turbo8 \
        libdouble-conversion3 libmd4c0 libb2-1 \
    && rm -rf /var/lib/apt/lists/*

# ---------- 2. Qt（只装必需组件）----------
# --archives 覆盖默认清单，跳过 qtwebengine 等数百 MB 的无用模块。
# icu 缺失会导致运行时崩溃，qtsvg 缺失会丢图标，不可省略。
RUN python3 -m pip install --break-system-packages -q aqtinstall \
    && aqt install-qt linux desktop "${QT_VERSION}" "linux_${QT_KIT}" \
        -m ${QT_CLIENT_MODULES} \
        --archives qtbase qtdeclarative qtsvg icu qttools qttranslations ${QT_CLIENT_MODULES} \
        --timeout 3600 \
        -O /opt/Qt \
    && rm -rf /root/.cache/pip \
    && test -f "${QT_ROOT_DIR}/lib/cmake/Qt6/Qt6Config.cmake"

# Android 目标（宿主机 Qt 已在上一步装好，这里补 android_arm64_v8a）
# 注意 aqt 的 android 架构名是 android_arm64_v8a，不是 android_arm64v8
RUN aqt install-qt linux android "${QT_VERSION}" android_arm64_v8a \
        -m ${QT_CLIENT_MODULES} qtwebview \
        --archives qtbase qtdeclarative qtsvg icu qttools qttranslations ${QT_CLIENT_MODULES} qtwebview \
        --timeout 3600 \
        -O /opt/Qt \
    && test -f /opt/Qt/${QT_VERSION}/android_arm64_v8a/qml/QtWebView/qmldir

# ---------- 2b. arm64 交叉编译（Linux 便携包 aarch64）----------
# 在 amd64 镜像里交叉编出 arm64 便携包，不依赖 arm64 构建节点。
#   gcc-aarch64-linux-gnu   交叉工具链
#   libc6-dev-arm64-cross   目标架构的 glibc 头文件
#   *:arm64                 运行时库，统一落在 /usr/lib/aarch64-linux-gnu
# ports 源须显式加上，Ubuntu main 源没有 arm64 的二进制包。
RUN dpkg --add-architecture arm64 \
    && if ! grep -q '^Architectures:' /etc/apt/sources.list.d/ubuntu.sources; then \
         sed -i '/^Types: deb/a Architectures: amd64' /etc/apt/sources.list.d/ubuntu.sources; \
       fi \
    && printf 'Types: deb\nURIs: http://ports.ubuntu.com/ubuntu-ports/\nSuites: noble noble-updates noble-security\nComponents: main universe\nArchitectures: arm64\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' \
        > /etc/apt/sources.list.d/ubuntu-ports.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
        libc6-dev-arm64-cross \
    && rm -rf /var/lib/apt/lists/*

# arm64 运行时库：交叉编译链接用 + 打包时收集
# 统一落在 /usr/lib/aarch64-linux-gnu，可直接作为 FK_SYSROOT_LIB
# 只装运行时包：-dev 包的头文件与 amd64 版路径相同会冲突，链接用 .so 稍后自建
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libssl3t64:arm64 libgit2-1.7:arm64 liblua5.4-0:arm64 libsqlite3-0:arm64 \
        libreadline8t64:arm64 \
        libglib2.0-0t64:arm64 libdbus-1-3:arm64 libexpat1:arm64 libzstd1:arm64 \
        libpcre2-16-0:arm64 libgraphite2-3:arm64 libharfbuzz0b:arm64 \
        libpng16-16t64:arm64 libjpeg-turbo8:arm64 libdouble-conversion3:arm64 \
        libmd4c0:arm64 libb2-1:arm64 libz1:arm64 \
        libfontconfig1:arm64 libfreetype6:arm64 libbrotli1:arm64 libuuid1:arm64 \
        libopengl0:arm64 libglx0:arm64 libegl1:arm64 libgl1:arm64 \
        libxkbcommon0:arm64 libxkbcommon-x11-0:arm64 \
        libx11-6:arm64 libx11-xcb1:arm64 libxau6:arm64 libxdmcp6:arm64 \
        libxrender1:arm64 libxfixes3:arm64 libxi6:arm64 libxtst6:arm64 \
        libxcb1:arm64 libxcb-icccm4:arm64 libxcb-image0:arm64 \
        libxcb-keysyms1:arm64 libxcb-randr0:arm64 libxcb-render0:arm64 \
        libxcb-render-util0:arm64 libxcb-shape0:arm64 libxcb-shm0:arm64 \
        libxcb-sync1:arm64 libxcb-util1:arm64 libxcb-xfixes0:arm64 \
        libxcb-xinerama0:arm64 libxcb-xkb1:arm64 libxcb-cursor0:arm64 \
        libvulkan1:arm64 \
    && rm -rf /var/lib/apt/lists/*

# 架构相关头文件：opensslconf.h / configuration.h 按架构不同，由 libssl-dev 提供。
# 直接安装 libssl-dev:arm64 会与 amd64 版的 /usr/include/openssl/*.h 冲突，
# 因此只下载解包，把 aarch64 架构目录下的整组头文件取出。
RUN set -eux; \
    apt-get update; \
    cd /tmp; \
    apt-get download libssl-dev:arm64; \
    mkdir -p fk-ssl-dev; \
    dpkg-deb -x libssl-dev_*_arm64.deb fk-ssl-dev; \
    mkdir -p /usr/include/aarch64-linux-gnu/openssl; \
    cp -r fk-ssl-dev/usr/include/aarch64-linux-gnu/openssl/. \
          /usr/include/aarch64-linux-gnu/openssl/; \
    rm -rf /tmp/fk-ssl-dev /tmp/libssl-dev_*.deb /var/lib/apt/lists/*; \
    test -f /usr/include/aarch64-linux-gnu/openssl/opensslconf.h; \
    test -f /usr/include/aarch64-linux-gnu/openssl/configuration.h

# 交叉编译链接名：运行时包只提供 libX.so.N，dev 包才提供 libX.so。
# 逐一建软链，避免安装 -dev:arm64 时与 amd64 版头文件冲突。
RUN cd /usr/lib/aarch64-linux-gnu \
    && for fk_name in \
         ssl crypto git2 lua5.4 sqlite3 readline \
         glib-2.0 gthread-2.0 gobject-2.0 gio-2.0 gmodule-2.0 \
         dbus-1 expat zstd pcre2-16 graphite2 harfbuzz png16 jpeg \
         double-conversion md4c b2 z fontconfig freetype uuid brotli \
         OpenGL GLX EGL GL xkbcommon xkbcommon-x11 \
         X11 X11-xcb Xau Xdmcp Xrender Xfixes Xi Xtst \
         xcb xcb-icccm xcb-image xcb-keysyms xcb-randr xcb-render \
         xcb-render-util xcb-shape xcb-shm xcb-sync xcb-util \
         xcb-xfixes xcb-xinerama xcb-xkb xcb-cursor vulkan; do \
         fk_real=$(ls -1 "lib${fk_name}.so."* 2>/dev/null | sort -V | tail -1); \
         [ -n "$fk_real" ] && ln -sf "$fk_real" "lib${fk_name}.so" || true; \
       done \
    && echo "[+] arm64 链接库：" && ls -1 libOpenGL.so libGLX.so libEGL.so libGL.so \
         libxkbcommon.so libfontconfig.so libfreetype.so libgit2.so libssl.so \
         libreadline.so libxcb.so libX11.so 2>/dev/null

# arm64 版 Qt：交叉编译 Linux 便携包用，与 amd64 版并列安装
# host 名必须是 linux_arm64（arm64 专用），arch 名 linux_gcc_arm64，
# 安装目录取 arch 名：/opt/Qt-arm64/<ver>/gcc_arm64
RUN aqt install-qt linux_arm64 desktop "${QT_VERSION}" "linux_gcc_arm64" \
        -m ${QT_CLIENT_MODULES} \
        --archives qtbase qtdeclarative qtsvg icu qttools qttranslations ${QT_CLIENT_MODULES} \
        --timeout 3600 \
        -O /opt/Qt-arm64 \
    && ls -d /opt/Qt-arm64/${QT_VERSION}/gcc_arm64/lib/cmake/Qt6

# ---------- 3. Android SDK / NDK ----------
RUN mkdir -p "${ANDROID_SDK_ROOT}/cmdline-tools" \
    && case "$(uname -m)" in \
         aarch64|arm64) FK_CLT=commandlinetools-linux-arm64-13114758_latest.zip ;; \
         *)             FK_CLT=commandlinetools-linux-13114758_latest.zip ;; \
       esac \
    && wget -q "https://dl.google.com/android/repository/${FK_CLT}" -O /tmp/cmdline-tools.zip \
    && unzip -q /tmp/cmdline-tools.zip -d "${ANDROID_SDK_ROOT}/cmdline-tools" \
    && mv "${ANDROID_SDK_ROOT}/cmdline-tools/cmdline-tools" "${ANDROID_SDK_ROOT}/cmdline-tools/latest" \
    && rm /tmp/cmdline-tools.zip \
    && yes | "${ANDROID_SDK_ROOT}/cmdline-tools/latest/bin/sdkmanager" \
        --sdk_root="${ANDROID_SDK_ROOT}" \
        "platforms;android-35" "platform-tools" "build-tools;35.0.0" \
        "ndk;${NDK_VERSION}" > /dev/null \
    && rm -rf "${ANDROID_SDK_ROOT}/.temp" "${ANDROID_SDK_ROOT}/.downloadIntermediates"

# ---------- 4. Android 第三方依赖（OpenSSL / libgit2）----------
# KDAB 的 ssl_3 产物带 _3 后缀，避免与系统 libcrypto/libssl 冲突。
# 放在镜像里，Android 构建就完全不需要联网拉依赖。
ENV FK_ANDROID_SSL_DIR=/opt/fk-android-deps/ssl
RUN mkdir -p /opt/fk-android-deps \
    && cd /opt/fk-android-deps \
    && git clone --depth 1 https://github.com/KDAB/android_openssl.git \
    && mkdir -p ssl \
    && rm -rf ssl/include \
    && cp -r android_openssl/ssl_3/include ssl/include \
    && cp android_openssl/ssl_3/arm64-v8a/libcrypto_3.so ssl/ \
    && cp android_openssl/ssl_3/arm64-v8a/libssl_3.so ssl/ \
    && rm -rf android_openssl \
    && git clone --depth 1 --branch v1.9.0 https://github.com/libgit2/libgit2.git \
    && cmake -S libgit2 -B libgit2/build \
        -DBUILD_SHARED_LIBS=ON -DBUILD_TESTS=OFF -DBUILD_CLI=OFF \
        -DCMAKE_SYSTEM_NAME=Android -DCMAKE_SYSTEM_VERSION=29 \
        -DCMAKE_ANDROID_ARCH_ABI=arm64-v8a \
        -DCMAKE_ANDROID_NDK="${ANDROID_NDK_ROOT}" \
        -DOPENSSL_INCLUDE_DIR=/opt/fk-android-deps/ssl/include \
        -DOPENSSL_CRYPTO_LIBRARY=/opt/fk-android-deps/ssl/libcrypto_3.so \
        -DOPENSSL_SSL_LIBRARY=/opt/fk-android-deps/ssl/libssl_3.so \
    && cmake --build libgit2/build --parallel "$(nproc)" \
    && cp /opt/fk-android-deps/libgit2/build/libgit2.so /opt/fk-android-deps/ssl/ \
    && rm -rf /opt/fk-android-deps/libgit2/build \
    && mkdir -p /opt/fk-android-deps/ssl/libgit2 \
    && rm -rf /opt/fk-android-deps/ssl/libgit2/include \
    && cp -r /opt/fk-android-deps/libgit2/include /opt/fk-android-deps/ssl/libgit2/include \
    && rm -rf /opt/fk-android-deps/libgit2 \
    && test -f /opt/fk-android-deps/ssl/libgit2.so \
    && test -f /opt/fk-android-deps/ssl/libgit2/include/git2.h \
    && test -f /opt/fk-android-deps/ssl/include/openssl/aes.h

# ---------- 4b. Gradle 全局镜像 ----------
# 国内构建时 repo.maven.apache.org 经常返回 429 (Too Many Requests)，
# 导致 Android 打包阶段 Gradle 解析依赖失败（例如 httpmime 429）。
# 写一个 init 脚本，把 Maven Central / Google / Gradle Plugin Portal
# 全部重定向到阿里云镜像，放到 /root/.gradle/init.gradle 全局生效。
RUN mkdir -p /root/.gradle \
    && cat > /root/.gradle/init.gradle <<'FK_GRADLE_INIT'
def fkRepoint = { ArtifactRepository repo ->
    if (!(repo instanceof MavenArtifactRepository)) {
        return
    }
    String url = repo.url.toString()
    if (url.contains('repo.maven.apache.org') || url.contains('repo1.maven.org')) {
        repo.url = 'https://maven.aliyun.com/repository/public'
    } else if (url.contains('dl.google.com')) {
        repo.url = 'https://maven.aliyun.com/repository/google'
    } else if (url.contains('plugins.gradle.org')) {
        repo.url = 'https://maven.aliyun.com/repository/gradle-plugin'
    }
}

settingsEvaluated { settings ->
    settings.pluginManagement.repositories.all { fkRepoint(it) }
}

allprojects { project ->
    project.buildscript.repositories.all { fkRepoint(it) }
    project.repositories.all { fkRepoint(it) }
}
FK_GRADLE_INIT

# ---------- 5. 自检 ----------
COPY distro/android/qt-addons.sh /opt/fk-android-deps/qt-addons.sh
RUN sh /opt/fk-android-deps/qt-addons.sh check "/opt/Qt/$QT_VERSION/android_arm64_v8a"
RUN set -eu; for kit in "$QT_ROOT_DIR" "/opt/Qt/$QT_VERSION/android_arm64_v8a" "/opt/Qt-arm64/$QT_VERSION/gcc_arm64"; do \
        for module in QtQuick3D/AssetUtils QtQuick3D/Physics QtQuick3D/Particles3D QtQuick/Particles QtQuick/Timeline QtQuick/VectorImage QtWebSockets; do \
            test -f "$kit/qml/$module/qmldir"; \
        done; \
        ls "$kit"/plugins/assetimporters/*assimp*.so "$kit"/plugins/imageformats/*qwebp*.so; \
    done
# 关键点：必须验证 Qt 自带工具的运行时库齐全，否则缺失要等到 FreeKill 配置阶段才暴露
# （例如 qmlimportscanner 缺 libglib-2.0.so.0 会直接 abort）。
# qmlimportscanner 不支持 --help（会返回非零），因此用 ldd 检查动态库是否可解析。
RUN git --version && cmake --version | head -1 && swig -version | head -3 \
    && patchelf --version \
    && ls /usr/lib/$(gcc -dumpmachine)/libgit2.so* \
    && qmake6 --version | tail -1 \
    && lrelease -version \
    && ldd "${QT_ROOT_DIR}/libexec/qmlimportscanner" | grep -q libglib-2.0 \
    && ! ldd "${QT_ROOT_DIR}/libexec/qmlimportscanner" | grep 'not found' \
    && ! ldd "${QT_ROOT_DIR}/bin/qmake6" | grep 'not found' \
    && ls "${ANDROID_NDK_ROOT}/toolchains/llvm/prebuilt/${NDK_HOST_TAG}/bin" > /dev/null \
    && test -f "${FK_ANDROID_SSL_DIR}/libgit2.so" \
    && test -f "${FK_ANDROID_SSL_DIR}/include/openssl/aes.h" \
    && test -f "${FK_ANDROID_SSL_DIR}/libgit2/include/git2.h" \
    && test -f /usr/include/xkbcommon/xkbcommon.h \
    && test -f "${QT_ROOT_DIR}/lib/cmake/Qt6GuiPrivate/Qt6GuiPrivateConfig.cmake" \
    && aarch64-linux-gnu-gcc --version | head -1 \
    && test -f /opt/Qt-arm64/${QT_VERSION}/gcc_arm64/lib/cmake/Qt6/Qt6Config.cmake \
    && test -f /root/.gradle/init.gradle \
    && echo "[+] 校验 arm64 架构相关头文件" \
    && test -f /usr/include/aarch64-linux-gnu/openssl/opensslconf.h \
    && test -f /usr/include/aarch64-linux-gnu/openssl/configuration.h \
    && echo "[+] 校验 arm64 交叉编译链接库" \
    && for fk_lib in \
         OpenGL GLX EGL GL ssl crypto git2 lua5.4 sqlite3 readline \
         xkbcommon fontconfig freetype z \
         X11 X11-xcb Xrender Xfixes Xi xcb xcb-icccm xcb-image \
         xcb-keysyms xcb-randr xcb-render xcb-shape xcb-xkb xcb-cursor ; do \
         test -f "/usr/lib/aarch64-linux-gnu/lib${fk_lib}.so" \
           || { echo "[x] 缺少 /usr/lib/aarch64-linux-gnu/lib${fk_lib}.so" >&2; exit 1; }; \
       done \
    && echo "FreeKill build image OK"

WORKDIR /workspace