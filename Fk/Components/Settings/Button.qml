// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Controls.impl as Impl
import QtQuick.Layouts

Basic.AbstractButton {
  id: control
  property bool primary: false
  property bool flat: false
  property bool compact: false
  property string symbol: ""
  property real iconSize: 18
  property int textSize: compact ? 13 : 14
  property color accent: Theme.jade
  property string hint: ""
  readonly property color foreground: !enabled ? Theme.muted : primary ? Theme.onAccent : accent

  hoverEnabled: true
  scale: down && Theme.animated ? 0.96 : 1
  Behavior on scale { enabled: Theme.animated; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
  horizontalPadding: compact ? 10 : 14
  implicitWidth: Math.max(implicitHeight, contentItem.implicitWidth + (text ? 2 * horizontalPadding : 0))
  implicitHeight: compact ? 32 : 36
  Accessible.name: text || hint
  Basic.ToolTip.visible: hint && (hovered || visualFocus)
  Basic.ToolTip.text: hint
  Basic.ToolTip.delay: 450
  HoverHandler { cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

  background: Rectangle {
    radius: Theme.smallRadius
    color: {
      if (!control.enabled) return control.flat ? "transparent" : Theme.disabled
      if (control.primary)
        return control.down ? Qt.darker(control.accent, 1.2) : control.hovered ? Qt.lighter(control.accent, 1.15) : control.accent
      if (control.down) return Theme.pressed
      if (control.hovered) return Theme.wash
      return control.flat ? "transparent" : Theme.panel
    }
    border.width: control.visualFocus ? 2 : control.flat || control.primary || !control.enabled ? 0 : 1
    border.color: control.visualFocus ? Theme.gold : Qt.alpha(control.accent, 0.39)
    Behavior on color { enabled: Theme.animated; ColorAnimation { duration: 110 } }
  }

  contentItem: Item {
    implicitWidth: parts.implicitWidth
    RowLayout {
      id: parts
      anchors.centerIn: parent
      width: Math.min(implicitWidth, parent.width)
      spacing: 6
      Impl.IconImage {
        id: thumbnail
        visible: status === Image.Ready
        Layout.preferredWidth: control.iconSize
        Layout.preferredHeight: control.iconSize
        source: control.icon.source
        sourceSize: Qt.size(40, 40)
        fillMode: Image.PreserveAspectFit
        color: control.icon.color
      }
      Icon {
        visible: !!control.symbol && thumbnail.status !== Image.Ready
        name: control.symbol
        color: control.foreground
        size: control.text ? 16 : 19
      }
      Text {
        visible: !!control.text
        Layout.fillWidth: true
        text: control.text
        textFormat: Text.PlainText
        font.pixelSize: control.textSize
        font.weight: Font.Medium
        color: control.foreground
        elide: Text.ElideRight
      }
    }
  }
}
