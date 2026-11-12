import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Components.Common
import Fk.Widgets as W

Item {
  id: root

  Rectangle {
    id: replayList
    width: parent.width - 120 //- replayDetail.width - 20
    height: parent.height - 20
    y: 10
    color: "#A0EFEFEF"
    radius: 8
    clip: true

    ListView {
      id: list
      clip: true
      anchors.fill: parent
      highlight: Rectangle { color: "lightsteelblue"; radius: 5 }
      highlightMoveDuration: 300
      model: ListModel {
        id: model
      }
      delegate: ColumnLayout{
        width: replayList.width
        height: list.currentIndex === index ? 114 : 64
        Behavior on height { NumberAnimation { duration: 200 } }
        spacing: -8

        RowLayout {
          width: parent.width
          height: 64
          Behavior on height { NumberAnimation { duration: 200 } }

          Item {
            Layout.preferredWidth: 80
            Layout.preferredHeight: 64
            property string g: general
            Avatar {
              id: avatar
              x: deputy_general ? 0 : 20
              y: 2
              width: 40
              height: 40
              general: parent.g
            }

            Avatar {
              anchors.left: avatar.right
              y: 2
              width: 40
              height: 40
              visible: !!deputy_general
              general: deputy_general || "diaochan"
            }

            Text {
              anchors.top: avatar.bottom
              anchors.topMargin: 2
              anchors.horizontalCenter: parent.horizontalCenter
              text: {
                let ret = Lua.tr(general);
                if (deputy_general) {
                  ret += "/" + Lua.tr(deputy_general);
                }
                return ret;
              }
            }
          }

          Text {
            Layout.preferredWidth: 60
            font.pixelSize: 20
            horizontalAlignment: Text.AlignHCenter
            // Layout.alignment: Qt.AlignTop
            text: {
              return ((result === 1) ? Lua.tr("Game Win") : ((result === 2) ? Lua.tr("Game Lose") : Lua.tr("Game Draw")));
            }
          }

          Text {
            font.pixelSize: 20
            Layout.preferredWidth: 100
            horizontalAlignment: Text.AlignHCenter
            text: Lua.tr(mode)
          }

          Text {
            font.pixelSize: 20
            Layout.preferredWidth: 60
            horizontalAlignment: Text.AlignHCenter
            text: Lua.tr(role)
          }

          Text {
            visible: isOffline
            font.pixelSize: 20
            Layout.preferredWidth: 180
            horizontalAlignment: Text.AlignHCenter
            text: serverDisplayName(server_addr)
          }

          Text {
            font.pixelSize: 20
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
            text: {
              const date = new Date(time * 1000);
              return `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()} ${addZero(date.getHours())}:${addZero(date.getMinutes())}:${addZero(date.getSeconds())}` // 结束时间
            }
          }
        }
        RowLayout {
          width: parent.width
          height: list.currentIndex === index ? 40 : 0
          Behavior on height { NumberAnimation { duration: 200 } }
          visible: list.currentIndex === index
          Behavior on opacity { OpacityAnimator { duration: 200 } }

          Button {
            id: replayBtn
            text: {
              let ret = Lua.tr("Replay Recording"); // 重放录像
              const query = Cpp.sqlquery(`
                SELECT * FROM myGameRecordings WHERE id = ${id};`);
              if (!query[0]) {
                ret = Lua.tr("Replay Expired"); // 录像已过期
              }
              return ret;
            }
            enabled: {
              if (list.currentIndex === -1) return false;
              if (text === Lua.tr("Replay Expired")) return false;
              if (!generalExists(general) || (deputy_general && !generalExists(deputy_general))) return false;
              return true;
            }
            Layout.fillWidth: true
            onClicked: {
              Config.observing = true;
              Config.replaying = true;
              //const mdata = model.get(list.currentIndex);
              Backend.playBlobRecord(id);
            }
          }

          Button {
            text: {
              let ret = Lua.tr("View Endgame"); // 查看终盘战况
              const query = Cpp.sqlquery(`
                SELECT * FROM myGameRoomData WHERE id = ${id};`);
              if (!query[0]) {
                ret = Lua.tr("Endgame Expired"); // 终盘已过期
              }
              return ret;
            }
            enabled: {
              if (list.currentIndex === -1) return false;
              if (text === Lua.tr("Endgame Expired")) return false;
              if (!generalExists(general) || (deputy_general && !generalExists(deputy_general))) return false;
              return true;
            }
            Layout.fillWidth: true
            onClicked: {
              Config.observing = true;
              Config.replaying = true;
              Backend.reviewGameOverScene(id);
            }
          }

          Button {
            text: {
              let ret = Lua.tr("Bookmark Replay"); // 收藏录像
              const query = Cpp.sqlquery(`
                SELECT * FROM starredRecording WHERE id = ${id};`);
              if (query[0]) {
                ret = Lua.tr("Already Bookmarked"); // 已收藏
              }
              return ret;
            }
            enabled: {
              if (list.currentIndex === -1) return false;
              if (text === Lua.tr("Already Bookmarked")) return false;
              if (replayBtn.text === Lua.tr("Replay Expired")) return false; // 录像已过期
              if (!generalExists(general) || (deputy_general && !generalExists(deputy_general))) return false;
              return true;
            }
            Layout.fillWidth: true
            onClicked: {
              const fileName = Backend.saveBlobRecordToFile(id);
              const safeFileName = (fileName + '.fk.rep').replace(/'/g, "''");
              Cpp.sqlquery(`REPLACE INTO starredRecording (id, replay_name, my_comment)
              VALUES (${id}, '${safeFileName}', '⭐');`);
              list.currentIndexChanged();
            }
          }
        }

        W.TapHandler {
          onTapped: {
            if (list.currentIndex === index) {
              list.currentIndex = -1;
            } else {
              list.currentIndex = index;
            }
          }
        }
      }
    }
  }

  Column {
    id: searchBar
    width: 108
    anchors.top: parent.top
    anchors.topMargin: 75
    anchors.right: parent.right
    anchors.rightMargin: 6
    spacing: 8

    TextField {
      id: searchEdit
      width: parent.width
      placeholderText: Lua.tr("Search") + " " + Lua.tr("General")
      onTextChanged: reloadModel()
    }

    TextField {
      id: serverSearchEdit
      width: parent.width
      visible: isOffline
      placeholderText: Lua.tr("Search") + " " + Lua.tr("Address")
      onTextChanged: reloadModel()
    }
  }

  property var allData: []
  property var serverNameMap: ({})
  readonly property bool isOffline: ClientInstance.peerAddress() === "127.0.0.1"

  Component.onCompleted: {
    if (isOffline) {
      // 单机启动展示本地所有录像
      serverNameMap = buildServerNameMap();
      allData = Cpp.sqlquery("SELECT * FROM myGameData ORDER BY id DESC;");
    } else {
      allData = ClientInstance.getMyGameData();
    }
    reloadModel();
  }

  function reloadModel() {
    model.clear();
    const kw = searchEdit.text.trim().toLowerCase();
    const serverKw = isOffline ? serverSearchEdit.text.trim().toLowerCase() : "";
    allData.forEach(s => {
      const name = s.general.toLowerCase();
      const deputy = (s.deputy_general || "").toLowerCase();
      const nameDisplay = Lua.tr(s.general).toLowerCase();
      const deputyDisplay = (s.deputy_general ? Lua.tr(s.deputy_general).toLowerCase() : "");
      if (kw && !name.includes(kw) && !deputy.includes(kw) &&
          !nameDisplay.includes(kw) && !deputyDisplay.includes(kw)) return;
      if (serverKw) {
        const addr = (s.server_addr || "").toLowerCase();
        const display = serverDisplayName(s.server_addr).toLowerCase();
        if (!addr.includes(serverKw) && !display.includes(serverKw)) return;
      }
      const row = Object.assign({}, s);
      row.id = parseInt(row.id);
      row.time = parseInt(row.time);
      row.pid = parseInt(row.pid);
      row.result = parseInt(row.result);
      model.append(row);
    });
  }

  function generalExists(name) {
    if (!name) return true;
    try { return !!Lua.evaluate(`Fk.generals['${name.replace(/'/g, "''")}']`); } catch (e) { return false; }
  }

  function serverDisplayName(addr) {
    if (!addr) return "";
    if (addr === "127.0.0.1") return Lua.tr("Console start"); // 单机启动
    const name = serverNameMap[addr];
    return name || addr;
  }

  function buildServerNameMap() {
    const map = {};
    try {
      const json = Config.conf?.serverListCache?.json;
      if (json) {
        const list = JSON.parse(json);
        if (list instanceof Array) {
          for (const s of list) {
            if (s.addr) map[s.addr] = s.name;
          }
        }
      }
    } catch (e) {}
    return map;
  }

  function addZero(temp) {
    if (temp < 10) return "0" + temp;
    else return temp;
  }
}
