// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import Fk

Basic.AbstractButton {
  id: control
  required property string label
  property string detail: Lua.tr("help: " + label)
  property string configKey: ""
  objectName: configKey
  property bool value: configKey ? Config[configKey] : false
  Layout.fillWidth: true
  padding: 0
  verticalPadding: 9
  hoverEnabled: true
  opacity: enabled ? 1 : 0.58
  Accessible.role: Accessible.CheckBox
  Accessible.checked: value
  Accessible.name: caption.text
  Accessible.description: explanation.text
  onClicked: if (configKey) Config[configKey] = !value
  HoverHandler { cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
  background: Rectangle {
    color: control.hovered && control.enabled ? Theme.wash : "transparent"
    radius: 6
    border.width: control.visualFocus ? 1 : 0
    border.color: Theme.gold
  }
  contentItem: RowLayout {
    spacing: 18
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 3
      Text {
        id: caption
        Layout.fillWidth: true
        color: Theme.ink
        text: Lua.tr(control.label)
        textFormat: Text.PlainText
        font.pixelSize: 15
        wrapMode: Text.Wrap
      }
      Text {
        id: explanation
        Layout.fillWidth: true
        text: control.detail
        visible: text && text !== "help: " + control.label
        textFormat: Text.PlainText
        color: Theme.muted
        font.pixelSize: 13
        wrapMode: Text.Wrap
      }
    }
    Rectangle {
      Layout.rightMargin: 2
      implicitWidth: 44
      implicitHeight: 24
      color: control.value ? Theme.jade : Theme.outline
      radius: height / 2
      Behavior on color { enabled: Theme.animated; ColorAnimation { duration: 120 } }
      Rectangle {
        width: 18
        height: 18
        radius: 9
        y: 3
        x: control.value ? 23 : 3
        color: control.value ? Theme.onAccent : Theme.panel
        Behavior on x { enabled: Theme.animated; NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
      }
    }
  }
}
