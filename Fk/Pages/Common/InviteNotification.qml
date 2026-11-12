// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Widgets as W

Rectangle {
  id: root
  width: 280
  height: 140
  color: "snow"
  radius: 8
  border.color: "#FFD700"
  border.width: 2

  property int inviteId: 0
  property string inviterName: ""
  property int roomId: 0
  property string gameMode: ""

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 12
    spacing: 8

    Text {
      text: Lua.tr("Invitation")
      font.pixelSize: 18
      font.bold: true
    }

    Text {
      text: Lua.tr("%1 invites you to room %2 (%3)").arg(root.inviterName).arg(root.roomId).arg(Lua.tr(root.gameMode))
      font.pixelSize: 14
      wrapMode: Text.WordWrap
      Layout.fillWidth: true
    }

    RowLayout {
      Layout.alignment: Qt.AlignRight
      spacing: 12

      W.ButtonContent {
        text: Lua.tr("Reject")
        onClicked: {
          Cpp.notifyServer("RespondInvite", JSON.stringify({ inviteId: root.inviteId, accept: false }));
          root.destroy();
        }
      }

      W.ButtonContent {
        text: Lua.tr("Accept")
        onClicked: {
          Cpp.notifyServer("RespondInvite", JSON.stringify({ inviteId: root.inviteId, accept: true }));
          root.destroy();
        }
      }
    }
  }

  Timer {
    id: expireTimer
    interval: 10000
    running: true
    onTriggered: root.destroy()
  }
}
