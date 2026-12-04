// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls

// 跨桌面/安卓统一尺寸按钮：不依赖平台 Material / FluentWinUI3 默认 inset，
// 防止在不同端上按钮大小不一、文字截断或因挤压无法点击。
AbstractButton {
  id: root

  property bool primary: false
  property bool dark: false
  property bool compact: false
  property bool activeToggle: false

  property color accentColor: "#E81A62"
  property color bgColor: dark ? "#334155" : "#F1F1F4"
  property color hoverBgColor: dark ? "#475569" : "#E4E4EA"
  property color downBgColor: dark ? "#1E293B" : "#D4D4DC"
  property color borderColor: dark ? "#64748B" : "#D0D0D8"
  property color textColor: dark ? "#F8FAFC" : "#1D1D1F"

  property int horizontalPad: compact ? 12 : 16
  property int minButtonWidth: compact ? 58 : 74
  property int fontPixelSize: compact ? 12 : 13

  padding: 0
  topInset: 0
  bottomInset: 0
  leftInset: 0
  rightInset: 0
  hoverEnabled: true

  implicitWidth: Math.max(minButtonWidth, btnLabel.implicitWidth + horizontalPad * 2)
  implicitHeight: compact ? 30 : 36

  HoverHandler {
    cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
  }

  background: Rectangle {
    radius: root.compact ? 6 : 8
    opacity: root.enabled ? 1.0 : 0.48
    color: {
      if (root.primary || root.activeToggle) {
        if (root.down) return Qt.darker(root.accentColor, 1.18);
        if (root.hovered) return Qt.lighter(root.accentColor, 1.08);
        return root.accentColor;
      }
      if (root.down) return root.downBgColor;
      if (root.hovered) return root.hoverBgColor;
      return root.bgColor;
    }
    border.width: (root.primary || root.activeToggle) ? 0 : 1
    border.color: root.borderColor

    Behavior on color {
      ColorAnimation { duration: 120 }
    }
  }

  contentItem: Text {
    id: btnLabel
    text: root.text
    textFormat: Text.PlainText
    font.pixelSize: root.fontPixelSize
    font.bold: root.primary || root.activeToggle
    color: (root.primary || root.activeToggle) ? "#FFFFFF" : root.textColor
    opacity: root.enabled ? 1.0 : 0.65
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
    leftPadding: root.horizontalPad
    rightPadding: root.horizontalPad
  }
}
