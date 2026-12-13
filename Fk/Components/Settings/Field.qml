// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import Fk

Basic.TextField {
  id: control
  property bool invalid: false
  property bool searchable: false
  Layout.fillWidth: true
  Layout.minimumWidth: 0
  implicitHeight: 38
  implicitWidth: 140
  leftPadding: searchable ? 36 : 12
  rightPadding: clearButton.visible ? 34 : 10
  font.pixelSize: 14
  color: Theme.ink
  placeholderTextColor: Theme.muted
  selectionColor: Theme.jade
  selectedTextColor: Theme.onAccent
  selectByMouse: true
  verticalAlignment: TextInput.AlignVCenter
  Accessible.name: placeholderText
  background: Rectangle {
    radius: Theme.smallRadius
    color: control.activeFocus ? Theme.panel : Theme.input
    border.color: control.invalid ? Theme.danger : control.activeFocus ? Theme.jade : Theme.outline
    border.width: control.activeFocus ? 2 : 1
    Icon {
      x: 11
      anchors.verticalCenter: parent.verticalCenter
      visible: control.searchable
      name: "search"
      color: Theme.muted
    }
  }
  Button {
    id: clearButton
    visible: control.searchable && control.length > 0
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    compact: true
    flat: true
    symbol: "close"
    hint: Lua.tr("Clear search")
    onClicked: {
      control.clear()
      control.forceActiveFocus()
    }
  }
}
