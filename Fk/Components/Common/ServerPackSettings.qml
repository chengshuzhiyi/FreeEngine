// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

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
  // 列表模型重建前记录滚动位置，重建后恢复，避免点下载后回弹到顶部
  property real pendingScrollY: -1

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
    pendingScrollY = packListView ? packListView.contentY : -1;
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
    if (pendingScrollY >= 0 && packListView) {
      const y = pendingScrollY;
      pendingScrollY = -1;
      packListView.restoreScroll(y);
    }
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

    // 顶部状态汇总与操作栏（分三行布局，彻底消除窄屏挤压）
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: headerCol.implicitHeight + 20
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

        // 第 1 行：状态汇总文本
        Text {
          Layout.fillWidth: true
          font.pixelSize: 14
          font.bold: true
          color: "#1D1D1F"
          wrapMode: Text.WordWrap
          text: {
            if (!Config.serverPackSyncSupported) {
              return PackSync.tr("PackSyncUnsupported");
            }
            if (root.allItems.length === 0) {
              return PackSync.tr("PackSyncNotConnected");
            }
            if (root.missingCount === 0) {
              return PackSync.tr("PackSyncAllReady");
            }
            return PackSync.tr("PackSyncSummary")
              .arg(root.allItems.length)
              .arg(root.readyCount)
              .arg(root.missingCount);
          }
        }

        // 第 2 行：操作按钮组（使用 Flow 自动换行，双端不挤压、不裁切）
        Flow {
          visible: Config.serverPackSyncSupported
          Layout.fillWidth: true
          spacing: 8

          PackActionButton {
            compact: true
            text: PackSync.tr("PackSyncRefresh")
            onClicked: {
              PackSync.bumpRevision();
              root.refresh();
            }
          }

          PackActionButton {
            visible: PackSync.missingServerPacks().length > 0
            enabled: !PackSync.downloading
            compact: true
            primary: true
            accentColor: "#E81A62"
            text: PackSync.tr("PackSyncDownloadAll")
            onClicked: {
              const list = PackSync.missingServerPacks();
              PackSync.enqueueDownload(list);
            }
          }

          PackActionButton {
            visible: !PackSync.downloading && PackSync.pendingReconnect
              && (PackSync.coreChanged || !PackSync.inStartedGame)
            compact: true
            primary: true
            accentColor: "#0D9488"
            text: PackSync.coreChanged ? PackSync.tr("PackSyncQuitGame") : PackSync.tr("PackSyncReturnLobby")
            onClicked: PackSync.applyDownloadedPacks()
          }
        }

        // 第 3 行：筛选切换 + 搜索框
        RowLayout {
          visible: Config.serverPackSyncSupported && root.allItems.length > 0
          Layout.fillWidth: true
          spacing: 8

          PackActionButton {
            compact: true
            activeToggle: root.onlyMissing
            accentColor: "#E81A62"
            text: PackSync.tr("PackSyncMissingOnly") + " (" + root.missingCount + ")"
            Layout.preferredWidth: implicitWidth
            Layout.minimumWidth: implicitWidth
            Layout.preferredHeight: implicitHeight
            onClicked: {
              root.onlyMissing = true;
              root.applyFilter();
            }
          }

          PackActionButton {
            compact: true
            activeToggle: !root.onlyMissing
            accentColor: "#E81A62"
            text: PackSync.tr("PackSyncShowAll") + " (" + root.allItems.length + ")"
            Layout.preferredWidth: implicitWidth
            Layout.minimumWidth: implicitWidth
            Layout.preferredHeight: implicitHeight
            onClicked: {
              root.onlyMissing = false;
              root.applyFilter();
            }
          }

          // 自绘搜索框：桌面与安卓视觉高度一致（30px），无 Material 下划线错位
          Rectangle {
            Layout.fillWidth: true
            Layout.minimumWidth: 120
            Layout.preferredHeight: 30
            radius: 6
            color: "#F8F8FA"
            border.color: searchInput.activeFocus ? "#E81A62" : "#D4D4DC"
            border.width: searchInput.activeFocus ? 1.5 : 1

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 6
              spacing: 4

              Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Text {
                  anchors.fill: parent
                  verticalAlignment: Text.AlignVCenter
                  text: PackSync.tr("PackSyncSearchPlaceholder")
                  color: "#9A9AA2"
                  font.pixelSize: 12
                  elide: Text.ElideRight
                  visible: searchInput.text === ""
                }

                TextInput {
                  id: searchInput
                  anchors.fill: parent
                  verticalAlignment: Text.AlignVCenter
                  font.pixelSize: 12
                  color: "#1D1D1F"
                  selectByMouse: true
                  onTextChanged: {
                    root.searchText = text;
                    root.applyFilter();
                  }
                }
              }

              Rectangle {
                visible: searchInput.text !== ""
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20
                radius: 10
                color: clearSearchHover.hovered ? "#E4E4EA" : "transparent"

                Text {
                  anchors.centerIn: parent
                  text: "×"
                  font.pixelSize: 14
                  color: "#71717A"
                }

                HoverHandler {
                  id: clearSearchHover
                  cursorShape: Qt.PointingHandCursor
                }
                MouseArea {
                  anchors.fill: parent
                  onClicked: searchInput.text = ""
                }
              }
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

        // 模型重建会把 contentY 重置为 0；这里在重建后恢复滚动位置。
        // 替换模型的瞬间 contentHeight 可能还没算完，所以最多再补两帧。
        function restoreScroll(y) {
          const apply = function (retries) {
            const maxY = Math.max(0, packListView.contentHeight - packListView.height);
            packListView.contentY = Math.min(y, maxY);
            if (retries > 0)
              Qt.callLater(function () { apply(retries - 1); });
          };
          apply(2);
        }

        delegate: Rectangle {
          id: card
          required property var modelData
          width: packListView.width - 12
          implicitHeight: cardLayout.implicitHeight + 20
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

              Flow {
                Layout.fillWidth: true
                spacing: 6

                Text {
                  text: card.modelData.title
                  font.pixelSize: 14
                  font.bold: true
                  color: "#1D1D1F"
                }

                Text {
                  visible: card.modelData.title !== card.modelData.name
                  text: "(" + card.modelData.name + ")"
                  font.pixelSize: 12
                  color: "#71717A"
                }

                Rectangle {
                  height: 20
                  width: badgeTxt.implicitWidth + 12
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

                Rectangle {
                  visible: card.modelData.required
                  height: 20
                  width: reqTxt.implicitWidth + 10
                  radius: 10
                  color: "#FEF3C7"
                  border.color: "#F59E0B"
                  border.width: 1

                  Text {
                    id: reqTxt
                    anchors.centerIn: parent
                    text: PackSync.tr("PackSyncRequiredTag")
                    font.pixelSize: 10
                    font.bold: true
                    color: "#B45309"
                  }
                }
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

            PackActionButton {
              visible: card.modelData.status !== "ready" && card.modelData.status !== "downloaded"
              enabled: card.modelData.status !== "queued" && card.modelData.status !== "downloading"
              compact: true
              primary: card.modelData.status === "missing" || card.modelData.status === "outdated" || card.modelData.status === "disabled"
              accentColor: card.modelData.status === "disabled" ? "#7C3AED"
                : (card.modelData.status === "outdated" ? "#D97706" : "#E81A62")
              Layout.alignment: Qt.AlignVCenter
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              text: {
                switch (card.modelData.status) {
                  case "disabled": return PackSync.tr("PackSyncEnable");
                  case "outdated": return PackSync.tr("PackSyncUpdate");
                  case "queued": return PackSync.tr("PackSyncStatusQueued");
                  case "downloading": return PackSync.tr("PackSyncStatusDownloading");
                  case "error": return PackSync.tr("PackSyncRetryFailed");
                  default: return PackSync.tr("PackSyncDownload");
                }
              }
              onClicked: PackSync.enqueueDownload([card.modelData.entry])
            }

            PackActionButton {
              // 必需包不能删：删掉会导致下次登录被强制重新下载
              visible: card.modelData.diskStatus !== "missing"
                && card.modelData.name !== "freekill-core"
                && !card.modelData.required
              enabled: !PackSync.downloading && card.modelData.status !== "queued" && card.modelData.status !== "downloading"
              compact: true
              accentColor: "#DC2626"
              Layout.alignment: Qt.AlignVCenter
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              text: PackSync.tr("PackSyncRemove")
              onClicked: {
                removeDialog.packName = card.modelData.name;
                removeDialog.open();
              }
            }
          }
        }
      }

      Text {
        anchors.centerIn: parent
        visible: Config.serverPackSyncSupported && root.allItems.length > 0 && root.filteredItems.length === 0
        text: root.onlyMissing && root.searchText.trim() === ""
          ? PackSync.tr("PackSyncAllReady")
          : PackSync.tr("PackSyncNoMatch")
        font.pixelSize: 14
        color: "#71717A"
      }
    }
  }

  MessageDialog {
    id: removeDialog
    property string packName: ""
    title: PackSync.tr("PackSyncRemove")
    informativeText: PackSync.tr("PackSyncRemoveConfirm").arg(removeDialog.packName)
    buttons: MessageDialog.Ok | MessageDialog.Cancel
    onButtonClicked: function (button) {
      if (button === MessageDialog.Ok) {
        Pacman.removePack(removeDialog.packName);
        Mediator.notify(null, "RefreshPackageList", "");
        PackSync.bumpRevision();
      }
      removeDialog.close();
    }
  }
}
