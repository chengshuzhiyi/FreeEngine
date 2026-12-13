#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
files=$(unzip -Z1 "$1")
for name in Qt6WebView Qt6WebViewQuick Qt6WebSockets \
    plugins_webview_qtwebview_android qml_QtWebView_qtwebviewquickplugin \
    qml_QtWebSockets_qmlwebsocketsplugin; do
  case "$files" in
    *"/lib${name}_arm64-v8a.so"*) ;;
    *) echo "APK 缺少 $name，请更新 Android Qt 套件及构建镜像。" >&2; exit 1 ;;
  esac
done
