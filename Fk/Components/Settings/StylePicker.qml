// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import Fk

Panel {
  id: root
  title: Lua.tr("Interface style")
  symbol: "palette"
  gap: 12

  GridLayout {
    id: grid
    Layout.fillWidth: true
    columns: width < 525 ? 2 : 4
    columnSpacing: 10
    rowSpacing: 10
    Repeater {
      model: Theme.styles
      delegate: Basic.AbstractButton {
        id: tile
        required property var modelData
        readonly property bool chosen: Theme.current.key === modelData.key
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 145
        Layout.preferredHeight: grid.columns === 4 ? 106 : 90
        objectName: "style_" + modelData.key
        text: Lua.tr(modelData.name)
        Accessible.name: text
        Accessible.role: Accessible.RadioButton
        Accessible.checked: chosen
        hoverEnabled: true
        padding: 4
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        onClicked: Theme.select(modelData.key, Config.playerMotion)
        scale: !Theme.animated ? 1 : down ? 0.97 : hovered ? 1.025 : 1
        Behavior on scale { enabled: Theme.animated; NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
        background: Rectangle {
          color: tile.modelData.panel
          radius: 8
          border.width: tile.chosen || tile.visualFocus ? 2 : 1
          border.color: tile.chosen || tile.visualFocus || tile.hovered ? Theme.jade : Theme.outline
        }
        contentItem: ColumnLayout {
          spacing: 0
          Scene {
            Layout.fillWidth: true
            Layout.fillHeight: true
            design: tile.modelData
            spread: 1
            animate: tile.hovered || tile.chosen
            Rectangle {
              visible: tile.chosen
              x: 6; y: 6
              width: 22; height: 22; radius: 11
              color: tile.modelData.accent
              border.color: tile.modelData.panel
              Icon {
                anchors.centerIn: parent
                size: 15
                name: "check"
                color: tile.modelData.panel
              }
            }
          }
          RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            Layout.leftMargin: 7
            Layout.rightMargin: 6
            spacing: 6
            Icon { name: tile.modelData.symbol; color: tile.modelData.accent; size: 17 }
            Text {
              Layout.fillWidth: true
              color: tile.modelData.ink
              text: tile.text
              font.pixelSize: 14
              font.weight: Font.DemiBold
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }

  Divider {}
  RowLayout {
    Layout.fillWidth: true
    spacing: 6
    Icon { name: "spark"; color: Theme.jade; visible: root.width > 370 }
    Text {
      Layout.fillWidth: true
      text: Lua.tr("Motion")
      font.pixelSize: 15
      font.weight: Font.Medium
      color: Theme.ink
      elide: Text.ElideRight
    }
    Repeater {
      model: ["Off", "Subtle", "Lively"]
      Button {
        required property int index
        required property string modelData
        objectName: "motion_" + index
        text: Lua.tr(modelData)
        compact: true
        primary: Config.playerMotion === index
        Accessible.checked: primary
        onClicked: Theme.select(Theme.current.key, index)
      }
    }
  }
  Text {
    Layout.fillWidth: true
    color: Theme.muted
    font.pixelSize: 13
    wrapMode: Text.Wrap
    text: Lua.tr(Config.playerMotion === 0 ? "No transitions or ambient effects."
        : Config.playerMotion === 1 ? "Gentle transitions for pages and controls."
        : "Page transitions with animated scenery.")
  }
}
