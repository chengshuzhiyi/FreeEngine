// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import Fk
import Fk.Components.Settings as S

Rectangle {
  id: root
  required property int roomId
  required property string roomName
  required property string gameMode
  required property int playerNum
  required property int capacity
  required property bool hasPassword
  required property bool outdated
  // 服务端根据本机包状态计算的可旁观标记：版本一致或可向房间快照版本同步时为 true
  required property bool watchable
  // 是否开局：-1 服务端未下发 / 0 等待中 / 1 已开局
  required property int started
  required property var timer
  signal join(int roomId, int count, int limit, string password)
  signal watch(int roomId, string password)
  readonly property bool modeMissingPacks: {
    const revision = PackSync.revision
    return Config.serverPackSyncSupported && PackSync.missingPacksForMode(gameMode).length > 0
  }
  height: 104
  radius: S.Theme.radius
  color: outdated ? S.Theme.disabled : S.Theme.panel
  border.color: hover.hovered ? S.Theme.jade : S.Theme.rule
  HoverHandler { id: hover }
  Behavior on border.color { enabled: S.Theme.animated; ColorAnimation { duration: 110 } }
  Rectangle {
    x: root.radius
    height: 2
    width: hover.hovered ? Math.max(0, parent.width - 2 * x) : 0
    color: S.Theme.jade
    Behavior on width { enabled: S.Theme.animated; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
  }
  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 10
    spacing: 3
    RowLayout {
      Layout.fillWidth: true
      spacing: 7
      Text {
        text: "#" + root.roomId
        color: S.Theme.gold
        font.pixelSize: 13
        font.weight: Font.DemiBold
      }
      Text {
        Layout.fillWidth: true
        text: PackSync.resolveGameModeName(root.gameMode)
        textFormat: Text.PlainText
        color: S.Theme.jade
        font.strikeout: root.outdated
        font.pixelSize: 13
        elide: Text.ElideRight
      }
      Text {
        visible: !root.outdated && root.modeMissingPacks
        text: PackSync.tr("PackSyncMissingTag")
        font.pixelSize: 11
        color: S.Theme.secondary
      }
      S.Icon { name: "lock"; size: 15; visible: root.hasPassword }
    }
    Text {
      Layout.fillWidth: true
      text: root.roomName
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: S.Theme.ink
      font.strikeout: root.outdated
      font.weight: Font.DemiBold
      font.pixelSize: 17
    }
    RowLayout {
      Layout.fillWidth: true
      spacing: 6
      Text {
        text: root.playerNum + "/" + root.capacity
        font.pixelSize: 15
        font.weight: Font.DemiBold
        color: root.playerNum >= root.capacity ? S.Theme.danger : S.Theme.muted
      }
      Text {
        visible: root.started === 0
        text: Lua.tr("Waiting")
        font.pixelSize: 12
        font.weight: Font.Medium
        color: S.Theme.secondary
      }
      Item { Layout.fillWidth: true; visible: !passwordEdit.visible }
      S.Field {
        id: passwordEdit
        objectName: "roomPassword_" + root.roomId
        visible: root.hasPassword && (!root.outdated || root.watchable)
        Layout.preferredHeight: 32
        placeholderText: Lua.tr("Room Password")
        font.pixelSize: 12
        echoMode: TextInput.Password
        onAccepted: {
          if (enterButton.enabled) enterButton.clicked()
          else if (watchButton.enabled) watchButton.clicked()
        }
      }
      S.Button {
        id: enterButton
        objectName: "joinRoom_" + root.roomId
        compact: true
        primary: true
        text: Lua.tr("Enter")
        enabled: !root.outdated && !root.timer.running && root.playerNum < root.capacity
        onClicked: {
          root.timer.start()
          root.join(root.roomId, root.playerNum, root.capacity, root.hasPassword ? passwordEdit.text : "")
        }
      }
      S.Button {
        id: watchButton
        objectName: "watchRoom_" + root.roomId
        compact: true
        text: Lua.tr("Observe")
        enabled: (!root.outdated || root.watchable) && !root.timer.running
        onClicked: {
          root.timer.start()
          root.watch(root.roomId, root.hasPassword ? passwordEdit.text : "")
        }
      }
    }
  }
}
