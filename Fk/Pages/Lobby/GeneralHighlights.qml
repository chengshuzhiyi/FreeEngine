// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Fk
import Fk.Components.Common
import Fk.Components.Settings as S

ColumnLayout {
  id: root
  required property ModeStatistics stats
  Layout.fillWidth: true
  spacing: 8
  S.Reveal { id: changeMode; view: root }
  Connections {
    target: root.stats
    function onSelectedModeChanged() { changeMode.play() }
  }

  RowLayout {
    visible: root.stats.source === "server" && (root.stats.localLeaders || root.stats.canSwitchLeaders)
    Layout.fillWidth: true
    spacing: 8
    Text {
      Layout.fillWidth: true
      text: Lua.tr(root.stats.localLeaders ? "General stats on this device" : "General stats on this server")
      font.pixelSize: 13
      color: S.Theme.muted
      wrapMode: Text.Wrap
    }
    S.Button {
      objectName: "switchGeneralSource"
      visible: root.stats.canSwitchLeaders
      compact: true
      symbol: "switchMode"
      text: Lua.tr(root.stats.localLeaders ? "Show server rankings" : "Show device rankings")
      onClicked: root.stats.preferLocalLeaders = !root.stats.localLeaders
    }
  }

  GridLayout {
    Layout.fillWidth: true
    columns: width < 470 ? 1 : 2
    columnSpacing: 12
    rowSpacing: 10

    component Ranking: S.Panel {
      id: panel
      required property bool byRate
      readonly property var ranked: byRate ? root.stats.highestRate : root.stats.mostPlayed
      title: Lua.tr(byRate ? "Highest win rates" : "Most played generals")
      symbol: byRate ? "badge" : "game"
      gap: 6
      padding: 12
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.preferredWidth: 240

      Repeater {
        model: panel.ranked
        RowLayout {
          id: row
          required property int index
          required property var modelData
          Layout.fillWidth: true
          spacing: 8
          Text {
            text: row.index + 1
            color: row.index === 0 ? S.Theme.gold : S.Theme.muted
            font.pixelSize: 14
            font.bold: true
          }
          Avatar {
            Layout.preferredWidth: 34
            Layout.preferredHeight: 34
            general: row.modelData.general
          }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
              Layout.fillWidth: true
              text: Lua.tr(row.modelData.general)
              textFormat: Text.PlainText
              elide: Text.ElideRight
              font.pixelSize: 14
              color: S.Theme.ink
            }
            Text {
              Layout.fillWidth: true
              text: Lua.tr("%1 wins / %2 games").arg(row.modelData.win).arg(row.modelData.total)
              elide: Text.ElideRight
              font.pixelSize: 12
              color: S.Theme.muted
            }
          }
          Text {
            text: panel.byRate ? root.stats.winRate(row.modelData) : Lua.tr("%1 games").arg(row.modelData.total)
            font.pixelSize: 15
            font.weight: Font.DemiBold
            color: panel.byRate ? S.Theme.jade : S.Theme.secondary
          }
        }
      }
      Text {
        visible: panel.ranked.length === 0
        Layout.fillWidth: true
        text: !root.stats.ready ? root.stats.sourceText
            : panel.byRate && root.stats.mostPlayed.length ? Lua.tr("No wins yet") : Lua.tr("No general records in this mode")
        font.pixelSize: 13
        color: S.Theme.muted
        wrapMode: Text.Wrap
      }
      Item { Layout.fillHeight: true; implicitHeight: 0 }
    }
    Ranking { byRate: true }
    Ranking { byRate: false }
  }
}
