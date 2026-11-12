// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Components.Common
import Fk.Widgets as W

Rectangle {
  id: root
  color: "#CCFAFAFB"
  radius: 8

  signal finish()

  property var playerList: []

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 16
    spacing: 12

    Text {
      text: Lua.tr("Invite Player")
      font.pixelSize: 24
      font.bold: true
      Layout.alignment: Qt.AlignHCenter
    }

    GridView {
      id: gridView
      Layout.fillWidth: true
      Layout.fillHeight: true
      model: root.playerList
      clip: true
      cellWidth: parent.width / 2 - 8
      cellHeight: 72
      delegate: Rectangle {
        width: gridView.cellWidth - 4
        height: gridView.cellHeight - 4
        color: "transparent"
        radius: 4

        RowLayout {
          anchors.fill: parent
          anchors.margins: 6
          spacing: 8

          Avatar {
            general: modelData.avatar || "unknown"
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
          }

          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
              text: modelData.name
              font.pixelSize: 14
            }
            Text {
              text: modelData.roomId > 0 ? Lua.tr("In Room %1").arg(modelData.roomId) : Lua.tr("In Lobby")
              font.pixelSize: 11
              color: "gray"
            }
          }

          W.ButtonContent {
            id: inviteBtn
            text: Lua.tr("Invite")
            Layout.preferredWidth: 56
            Layout.preferredHeight: 28
            onClicked: {
              Cpp.notifyServer("InvitePlayer", JSON.stringify({ targetId: modelData.id }));
              inviteBtn.enabled = false;
              cooldownTimer.start();
            }
            Timer {
              id: cooldownTimer
              interval: 5000
              onTriggered: inviteBtn.enabled = true
            }
          }
        }
      }
    }

    W.ButtonContent {
      text: Lua.tr("Close")
      Layout.alignment: Qt.AlignHCenter
      onClicked: root.finish()
    }
  }

  function setData(data) {
    root.playerList = data;
  }
}
