// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts

Rectangle {
  id: panel
  default property alias rows: body.data
  property string title: ""
  property string symbol: ""
  property int padding: width < 520 ? 12 : 18
  property int gap: 0
  Layout.fillWidth: true
  color: Theme.panel
  radius: Theme.radius
  border.color: Theme.rule
  implicitHeight: body.implicitHeight + 24

  ColumnLayout {
    id: body
    x: panel.padding
    y: 12
    width: Math.max(0, panel.width - 2 * panel.padding)
    spacing: panel.gap
    RowLayout {
      visible: !!panel.title
      Layout.fillWidth: true
      Layout.bottomMargin: 5
      spacing: 8
      Icon { name: panel.symbol; visible: !!name }
      Text {
        Layout.fillWidth: true
        text: panel.title
        textFormat: Text.PlainText
        color: Theme.ink
        font.pixelSize: 16
        font.weight: Font.DemiBold
        wrapMode: Text.Wrap
      }
    }
  }
}
