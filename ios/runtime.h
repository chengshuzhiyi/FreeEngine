// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

class QQmlEngine;

// iOS 启动期把随包资源铺到沙盒可写目录并切换工作目录。
// 必须在安装日志处理器、打开任何相对路径文件之前调用；
// QApplication 构造后还要再调一次（QIOSIntegration 会把 cwd 切回只读 bundle）。
bool prepareIosData(QString *error);

// 安装 QML URL 拦截器，兼容低版本 Qt 的 list<var> 元素刷新问题。
void installIosMarkRefresh(QQmlEngine *engine);
