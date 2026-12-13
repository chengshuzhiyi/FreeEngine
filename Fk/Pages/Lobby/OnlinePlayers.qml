// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import Fk
import Fk.Components.Common
import Fk.Components.Settings as S

ColumnLayout {
  id: root
  required property bool supported
  required property bool foreground
  readonly property bool listening: visible && supported && foreground
  signal openProfile(int playerId)
  property var players: []
  property bool failed: false
  property bool loaded: false
  spacing: 8

  function refresh() {
    if (!listening || timeout.running || throttle.running) return
    timeout.start()
    throttle.start()
    Cpp.notifyServer("GetOnlinePlayers", "")
  }
  onListeningChanged: if (listening) Qt.callLater(refresh)
  Component.onCompleted: Qt.callLater(refresh)
  Timer { id: throttle; interval: 1200 }
  Timer { id: timeout; interval: 5000; onTriggered: root.failed = true }
  Timer {
    running: root.listening
    repeat: true
    interval: 20000
    onTriggered: root.refresh()
  }
  Connections {
    target: Mediator
    function onCommandGot(sender, command, data) {
      if (command !== "OnlinePlayers" || !timeout.running) return
      timeout.stop()
      root.failed = false
      root.loaded = true
      const rows = Array.from(data || [])
      function rank(p) {
        return p.id === Cpp.self.id ? -1 : p.state === "lobby" ? 0 : p.state === "room" ? 1 : 2
      }
      rows.sort((a,b) => rank(a) - rank(b) || a.id - b.id)
      if (rows.length === root.players.length && rows.every((p,i) => {
        const old = root.players[i]
        return old.id === p.id && old.state === p.state && old.name === p.name && old.avatar === p.avatar
      })) return
      const offset = list.contentY
      root.players = rows
      list.contentY = Math.min(offset, Math.max(0, list.contentHeight - list.height))
    }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: 6
    S.Field {
      id: search
      objectName: "onlineSearch"
      searchable: true
      placeholderText: Lua.tr("Find a player")
      onTextChanged: list.positionViewAtBeginning()
    }
    S.Button {
      objectName: "refreshPlayers"
      symbol: "reset"
      hint: Lua.tr("Refresh")
      enabled: !timeout.running && !throttle.running
      onClicked: root.refresh()
    }
  }
  Text {
    Layout.fillWidth: true
    text: root.failed ? Lua.tr("Refresh failed. Try again.")
        : !root.loaded ? Lua.tr("Loading players…")
        : list.count ? Lua.tr("%1 online · View profile").arg(list.count) : Lua.tr("No matching players")
    font.pixelSize: 12
    wrapMode: Text.Wrap
    color: root.failed ? S.Theme.danger : S.Theme.muted
  }
  ListView {
    id: list
    Layout.fillWidth: true
    Layout.fillHeight: true
    clip: true
    spacing: 4
    boundsBehavior: Flickable.StopAtBounds
    Basic.ScrollBar.vertical: Basic.ScrollBar { width: 7 }
    model: {
      const term = search.text.trim().toLowerCase()
      return !term ? root.players : root.players.filter(p =>
          String(p.id).includes(term) || (!Config.hideScreenName && p.name.toLowerCase().includes(term)))
    }
    delegate: Basic.AbstractButton {
      id: row
      required property var modelData
      readonly property bool self: modelData.id === Cpp.self.id
      objectName: "onlinePlayer_" + modelData.id
      width: list.width - 6
      height: 58
      horizontalPadding: 8
      hoverEnabled: true
      Accessible.name: nickname.text + " · " + Lua.tr("Player profile")
      HoverHandler { cursorShape: Qt.PointingHandCursor }
      background: Rectangle {
        color: row.hovered || row.self ? S.Theme.wash : S.Theme.panel
        radius: S.Theme.smallRadius
        Behavior on color { enabled: S.Theme.animated; ColorAnimation { duration: 100 } }
        border.color: row.hovered || row.visualFocus ? S.Theme.jade : S.Theme.rule
      }
      contentItem: RowLayout {
        spacing: 9
        Avatar {
          general: row.modelData.avatar || "blank_shibing"
          Layout.preferredWidth: 38
          Layout.preferredHeight: 38
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 3
          Text {
            id: nickname
            Layout.fillWidth: true
            text: (Config.hideScreenName ? Lua.tr("Player") : row.modelData.name) + (row.self ? Lua.tr(" (me)") : "")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: 14
            font.weight: Font.DemiBold
            color: S.Theme.ink
          }
          RowLayout {
            spacing: 5
            Rectangle {
              implicitWidth: 6; implicitHeight: 6; radius: 3
              color: row.modelData.state === "lobby" ? "#258569" : row.modelData.state === "room" ? "#5481a5" : "#c28b35"
            }
            Text {
              text: Lua.tr(row.modelData.state === "lobby" ? "In lobby" : row.modelData.state === "room" ? "In room" : "In game")
              color: S.Theme.muted
              font.pixelSize: 12
            }
          }
        }
        S.Icon { name: "back"; rotation: 180; size: 15; color: S.Theme.jade }
      }
      onClicked: root.openProfile(modelData.id)
    }
  }
}
