// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Widgets as W

Item {
  id: root

  property bool onlyMissing: true
  property string searchText: ""
  property var allItems: []
  property var filteredItems: []
  property int readyCount: 0
  property int missingCount: 0

  function refresh() {
    if (!Config.serverPackSyncSupported) {
      allItems = [];
      filteredItems = [];
      readyCount = 0;
      missingCount = 0;
      return;
    }

    const list = PackSync.allServerPacksWithStatus();
    let ready = 0;
    let missing = 0;
    for (let i = 0; i < list.length; i++) {
      if (list[i].status === "ready") ready++;
      else missing++;
    }
    allItems = list;
    readyCount = ready;
    missingCount = missing;
    applyFilter();
  }

  function applyFilter() {
    const q = searchText.trim().toLowerCase();
    const out = [];
    for (let i = 0; i < allItems.length; i++) {
      const it = allItems[i];
      if (onlyMissing && it.status === "ready") continue;
      if (q !== "" && it.searchBlob.indexOf(q) === -1) continue;
      out.push(it);
    }
    filteredItems = out;
  }

  Connections {
    target: PackSync
    function onRevisionChanged() {
      root.refresh();
    }
  }

  Component.onCompleted: refresh()

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 12
    spacing: 10

    // 顶部状态汇总栏
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: headerCol.implicitHeight + 16
      radius: 8
      color: "#FFFFFF"
      border.color: "#E4E4E8"
      border.width: 1

      ColumnLayout {
        id: headerCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: 10
        spacing: 8

        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          Text {
            Layout.fillWidth: true
            font.pixelSize: 14
            font.bold: true
            color: "#1D1D1F"
            wrapMode: Text.WordWrap
            text: {
              if (!Config.serverPackSyncSupported) {
                return Lua.tr("PackSyncUnsupported");
              }
              if (root.allItems.length === 0) {
                return Lua.tr("PackSyncNotConnected");
              }
              if (root.missingCount === 0) {
                return Lua.tr("PackSyncAllReady");
              }
              return Lua.tr("PackSyncSummary")
                .arg(root.allItems.length)
                .arg(root.readyCount)
                .arg(root.missingCount);
            }
          }

          Button {
            text: Lua.tr("PackSyncRefresh")
            font.pixelSize: 12
            onClicked: {
              PackSync.bumpRevision();
              root.refresh();
            }
          }

          Button {
            visible: Config.serverPackSyncSupported && PackSync.missingServerPacks().length > 0
            enabled: !PackSync.downloading
            highlighted: true
            font.pixelSize: 12
            text: Lua.tr("PackSyncDownloadAll")
            onClicked: {
              const list = PackSync.missingServerPacks();
              PackSync.enqueueDownload(list);
            }
          }

          Button {
            visible: !PackSync.downloading && PackSync.pendingReconnect
              && (PackSync.coreChanged || !PackSync.inStartedGame)
            highlighted: true
            font.pixelSize: 12
            text: PackSync.coreChanged
              ? Lua.tr("PackSyncRestartApply")
              : Lua.tr("PackSyncReconnectApply")
            onClicked: PackSync.applyDownloadedPacks()
          }
        }

        RowLayout {
          visible: Config.serverPackSyncSupported && root.allItems.length > 0
          Layout.fillWidth: true
          spacing: 8

          Button {
            checkable: true
            checked: root.onlyMissing
            font.pixelSize: 12
            text: Lua.tr("PackSyncMissingOnly") + " (" + root.missingCount + ")"
            onClicked: {
              root.onlyMissing = true;
              root.applyFilter();
            }
          }

          Button {
            checkable: true
            checked: !root.onlyMissing
            font.pixelSize: 12
            text: Lua.tr("PackSyncShowAll") + " (" + root.allItems.length + ")"
            onClicked: {
              root.onlyMissing = false;
              root.applyFilter();
            }
          }

          TextField {
            Layout.fillWidth: true
            placeholderText: Lua.tr("PackSyncSearchPlaceholder")
            font.pixelSize: 12
            onTextChanged: {
              root.searchText = text;
              root.applyFilter();
            }
          }
        }
      }
    }

    // 扩展包列表
    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true

      ListView {
        id: packListView
        anchors.fill: parent
        clip: true
        spacing: 8
        model: root.filteredItems
        ScrollBar.vertical: W.CommonScrollBar {}

        delegate: Rectangle {
          id: card
          required property var modelData
          width: packListView.width - 10
          implicitHeight: cardLayout.implicitHeight + 16
          radius: 8
          color: "#FFFFFF"
          border.color: modelData.status === "ready" ? "#E4E4E8" : "#E5C6D1"
          border.width: 1

          RowLayout {
            id: cardLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: 10
            spacing: 10

            ColumnLayout {
              Layout.fillWidth: true
              spacing: 4

              RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                  text: card.modelData.title
                  font.pixelSize: 14
                  font.bold: true
                  color: "#1D1D1F"
                  elide: Text.ElideRight
                  Layout.maximumWidth: card.width * 0.55
                }

                Text {
                  visible: card.modelData.title !== card.modelData.name
                  text: "(" + card.modelData.name + ")"
                  font.pixelSize: 12
                  color: "#71717A"
                  elide: Text.ElideRight
                }

                Rectangle {
                  Layout.preferredHeight: 20
                  Layout.preferredWidth: badgeTxt.implicitWidth + 12
                  radius: 10
                  color: PackSync.statusColor(card.modelData.status)

                  Text {
                    id: badgeTxt
                    anchors.centerIn: parent
                    text: PackSync.statusLabel(card.modelData.status)
                    font.pixelSize: 11
                    font.bold: true
                    color: "#FFFFFF"
                  }
                }

                Item { Layout.fillWidth: true }
              }

              Text {
                visible: card.modelData.summary !== ""
                Layout.fillWidth: true
                text: card.modelData.summary
                font.pixelSize: 12
                color: "#52525B"
                wrapMode: Text.WordWrap
              }
            }

            Button {
              visible: card.modelData.status !== "ready" && card.modelData.status !== "downloaded"
              enabled: card.modelData.status !== "queued" && card.modelData.status !== "downloading"
              font.pixelSize: 12
              text: {
                switch (card.modelData.status) {
                  case "disabled": return Lua.tr("PackSyncEnable");
                  case "outdated": return Lua.tr("PackSyncUpdate");
                  case "queued": return Lua.tr("PackSyncStatusQueued");
                  case "downloading": return Lua.tr("PackSyncStatusDownloading");
                  case "error": return Lua.tr("PackSyncRetryFailed");
                  default: return Lua.tr("PackSyncDownload");
                }
              }
              onClicked: PackSync.enqueueDownload([card.modelData.entry])
            }
          }
        }
      }

      Text {
        anchors.centerIn: parent
        visible: Config.serverPackSyncSupported && root.allItems.length > 0 && root.filteredItems.length === 0
        text: root.onlyMissing && root.searchText.trim() === ""
          ? Lua.tr("PackSyncAllReady")
          : (PackSync.isEnglish() ? "No matching packages" : "没有找到匹配的扩展包")
        font.pixelSize: 14
        color: "#71717A"
      }
    }
  }
}
