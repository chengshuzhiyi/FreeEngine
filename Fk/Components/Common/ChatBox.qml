// SPDX-License-Identifier: GPL-3.0-or-later

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk

import LunarLtk
import Fk.Components.Settings as S

Rectangle {
  id: chat
  color: "transparent"
  property bool isLobby: false
  property alias textColor: chatLogBox.textColor
  property alias highlightColor: chatLogBox.highlightColor

  function append(chatter) {
    chatLogBox.append({ logText: chatter })
  }

  function toggleEmoji() {
    soundSelector.visible = false
    emojiSelector.visible = !emojiSelector.visible
  }

  function submit() {
    opTimer.start()
    chatEdit.accepted()
  }

  function loadSkills() {
    for (let i = 1; i <= 23; i++) {
      skills.append({ name: "fastchat_m", idx: i });
    }
  }

  Timer {
    id: opTimer
    interval: 1500
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: 0

    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true

      LogEdit {
        id: chatLogBox
        anchors.fill: parent
        anchors.margins: 10
        //font.pixelSize: 14
      }
    }

    GridView {
      id: emojiSelector
      Layout.fillWidth: true
      Layout.preferredHeight: 120
      cellHeight: 48
      cellWidth: 48
      model: 59
      visible: false
      clip: true
      delegate: ItemDelegate {
        id: emoji
        required property int index
        Image {
          height: 32; width: 32
          anchors.centerIn: parent
          source: Cpp.path + "/image/emoji/" + emoji.index
        }
        onClicked: chatEdit.insert(chatEdit.cursorPosition,
                                   "{emoji" + index + "}");
      }
    }

    ListView {
      id: soundSelector
      Layout.fillWidth: true
      Layout.preferredHeight: 180
      visible: false
      clip: true
      ScrollBar.vertical: ScrollBar {}
      model: ListModel {
        id: skills
      }
      // onVisibleChanged: {skills.clear(); loadSkills();}

      delegate: ItemDelegate {
        required property string name
        required property int idx
        width: soundSelector.width
        height: 30
        text: Lua.tr("$" + name + (idx ? idx.toString() : ""))

        onClicked: {
          opTimer.start();
          const general = Lua.selfPlayer.general;
          let skill = "fastchat_m";
          if (general !== "") {
            const data = Ltk.getGeneralDetail(general);
            const gender = data.gender;
            if (gender !== 1) {
              skill = "fastchat_f";
            }
          }
          Cpp.notifyServer(
            "Chat",
            {
              type: chat.isLobby ? 1 : 2,
              msg: "$" + skill + ":" + idx
            }
          );
          soundSelector.visible = false;
        }
      }
    }

    RowLayout {
      Layout.fillWidth: true
      spacing: chat.isLobby ? 4 : 5
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: chat.isLobby ? 32 : 28
        color: chat.isLobby ? S.Theme.input : "#040403"
        radius: 3
        border.width: 1
        border.color: chat.isLobby ? (chatEdit.activeFocus ? S.Theme.jade : S.Theme.outline) : "#A6967A"

        TextInput {
          id: chatEdit
          objectName: chat.isLobby ? "lobbyChatInput" : "roomChatInput"
          anchors.fill: parent
          anchors.margins: 6
          color: chat.isLobby ? S.Theme.ink : "white"
          verticalAlignment: TextInput.AlignVCenter
          clip: true
          font.pixelSize: 14
          maximumLength: 300

          onAccepted: {
            if (text != "") {
              Cpp.notifyServer(
                "Chat",
                {
                  type: chat.isLobby ? 1 : 2,
                  msg: text
                }
              );
              text = "";
            }
          }
        }
      }

      MetroButton {
        id: soundBtn
        text: "🗨️"
        visible: !chat.isLobby
        enabled: !opTimer.running;
        onClicked: {
          emojiSelector.visible = false;
          soundSelector.visible = !soundSelector.visible;
        }
      }

      MetroButton {
        visible: !chat.isLobby
        text: "😃"
        onClicked: chat.toggleEmoji()
      }

      MetroButton {
        visible: !chat.isLobby
        text: "✔️"
        enabled: !opTimer.running;
        onClicked: chat.submit()
      }
      S.Button {
        visible: chat.isLobby
        symbol: "smile"
        compact: true
        hint: Lua.tr("Emoji")
        onClicked: chat.toggleEmoji()
      }
      S.Button {
        objectName: "lobbyChatSend"
        visible: chat.isLobby
        symbol: "send"
        primary: true
        compact: true
        hint: Lua.tr("Send")
        enabled: !opTimer.running
        onClicked: chat.submit()
      }
    }
  }

  Component.onCompleted: {
    loadSkills();
  }
}
