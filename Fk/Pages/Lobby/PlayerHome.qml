// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Fk
import Fk.Components.Common
import Fk.Components.Settings as S

Item {
  id: root
  required property ModeStatistics stats
  signal finish()
  signal switchMode()
  readonly property string title: Config.hideAllTitles ? "" : stats.own
      ? Config.myTitle : Config.titleForPlayer(stats.playerId).title
  readonly property bool narrow: width < 550
  readonly property int inset: width < 720 || height < 460 ? 12 : 22
  property bool picking: false
  S.Reveal { id: enter; view: root }
  onVisibleChanged: if (visible) enter.play()
  onPickingChanged: enter.play()
  Component.onCompleted: enter.play()

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: root.inset
    spacing: 14
    visible: !root.picking
    RowLayout {
      Layout.fillWidth: true
      spacing: 12
      S.Icon { name: S.Theme.current.symbol; size: 23; color: S.Theme.gold }
      Text {
        Layout.fillWidth: true
        text: Lua.tr(root.stats.own ? "My profile" : "Player profile")
        font.pixelSize: 20
        font.weight: Font.DemiBold
        color: S.Theme.ink
      }
      S.Button {
        visible: root.stats.canEdit
        objectName: "chooseArt"
        enabled: !root.stats.savingSignature
        symbol: "image"
        text: Lua.tr("Choose artwork")
        onClicked: root.picking = true
      }
      S.Button {
        objectName: "homeBack"
        enabled: !root.stats.savingSignature
        symbol: "close"
        hint: Lua.tr("Close")
        flat: true
        onClicked: root.finish()
      }
    }
    Text {
      Layout.fillHeight: true
      Layout.fillWidth: true
      visible: !root.stats.ready
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      text: root.stats.own || root.stats.source === "pending" ? root.stats.sourceText
          : Lua.tr("Profile unavailable. The player may have gone offline.")
      font.pixelSize: 15
      color: S.Theme.muted
      wrapMode: Text.Wrap
    }

    RowLayout {
      id: body
      Layout.fillHeight: true
      Layout.fillWidth: true
      visible: root.stats.ready
      spacing: 16
      ProfileArt {
        Layout.preferredWidth: Math.min(Math.max(174, body.width * 0.30), body.height * 0.85)
        Layout.fillHeight: true
        visible: !root.narrow
        general: root.stats.general || root.stats.avatar
      }
      S.Page {
        id: details
        Layout.fillWidth: true
        Layout.fillHeight: true
        margin: 5
        Rectangle {
          Layout.fillWidth: true
          implicitHeight: header.implicitHeight + 32
          radius: S.Theme.radius
          color: S.Theme.base
          S.Scene {
            anchors.fill: parent
            artOpacity: parent.width < 475 ? 0.35 : 0.58
          }
          ColumnLayout {
            id: header
            anchors.centerIn: parent
            width: parent.width - 32
            spacing: 8
            RowLayout {
              Layout.fillWidth: true
              spacing: 12
              Avatar {
                Layout.preferredWidth: 52
                Layout.preferredHeight: 52
                general: root.stats.avatar || "blank_shibing"
              }
              ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                  Layout.fillWidth: true
                  text: Config.hideScreenName ? Lua.tr("Player") : root.stats.playerName
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  font.pixelSize: 21
                  font.weight: Font.DemiBold
                  color: "#fff9e9"
                }
                Text {
                  Layout.fillWidth: true
                  text: root.title || ("ID " + root.stats.playerId)
                  visible: !!root.title || !Config.hideScreenName
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  font.pixelSize: 13
                  color: S.Theme.lightGold
                }
              }
              S.Button {
                objectName: "homeSwitchMode"
                symbol: "switchMode"
                Layout.maximumWidth: header.width * 0.52
                compact: true
                enabled: root.stats.ready && !root.stats.savingSignature
                text: root.stats.sourceText + " · " + root.stats.modeName(root.stats.selectedMode)
                hint: text
                onClicked: root.switchMode()
              }
            }
            ProfileSignature { stats: root.stats }
            Rectangle { Layout.fillWidth: true; color: Qt.alpha(S.Theme.mist, 0.3); implicitHeight: 1 }
            RowLayout {
              Layout.fillWidth: true
              Repeater {
                model: [Lua.tr("Matches"),Lua.tr("Wins"),Lua.tr("Win Rate")]
                ColumnLayout {
                  id: metric
                  required property string modelData
                  required property int index
                  Layout.fillWidth: true
                  Layout.preferredWidth: 110
                  spacing: 1
                  Text {
                    text: metric.modelData
                    color: S.Theme.mist
                    font.pixelSize: 13
                  }
                  Text {
                    text: metric.index === 0 ? root.stats.current.total : metric.index === 1
                          ? root.stats.current.win : root.stats.winRate(root.stats.current)
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    color: S.Theme.lightGold
                  }
                }
              }
            }
          }
        }
        ProfileArt {
          visible: root.narrow
          Layout.fillWidth: true
          Layout.preferredHeight: Math.min(360, details.width * 0.86)
          general: root.stats.general || root.stats.avatar
        }
        GeneralHighlights { stats: root.stats }
        Text {
          Layout.fillWidth: true
          text: {
            const stats = root.stats
            if (stats.source === "server" && stats.current.total > 0) {
              if (!stats.mostPlayed.length)
                return Lua.tr("Match totals do not include individual general picks. Rankings require recorded picks.")
              const count = stats.mostPlayed[0].appearances
              if (count > 0 && count < stats.current.total)
                return Lua.tr("The server recorded %1 general appearances. Matches without recorded picks are excluded from these rankings.").arg(count)
            }
            return Lua.tr("General records count both primary and deputy appearances.")
          }
          font.pixelSize: 12
          color: S.Theme.muted
          wrapMode: Text.Wrap
        }
      }
    }
  }

  Loader {
    active: root.picking
    anchors.fill: parent
    anchors.margins: root.inset
    sourceComponent: ProfilePicker {
      avatars: true
      artwork: true
      margin: 0
      selected: root.stats.general || root.stats.avatar
      saving: root.stats.saving
      failed: root.stats.saveFailed
      localOnly: !root.stats.homesSupported
      onCancelled: root.picking = false
      onConfirmed: id => root.stats.saveShowcase(id)
      Component.onCompleted: root.stats.saveFailed = false
      Connections {
        target: root.stats
        function onShowcaseSaved() { root.picking = false }
      }
    }
  }
}
