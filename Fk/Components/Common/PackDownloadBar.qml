// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Widgets as W

Item {
  id: root
  anchors.fill: parent
  z: 950

  readonly property bool barVisible: !PackSync.blockingPageActive && !PackSync.barDismissed
    && (PackSync.downloading || PackSync.pendingReconnect || PackSync.errorCount > 0)

  Rectangle {
    id: pill
    visible: root.barVisible
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: 16
    anchors.bottomMargin: 64
    width: Math.min(parent.width - 32, Math.max(260, pillRow.implicitWidth + 24))
    height: 44
    radius: 10
    color: {
      if (PackSync.downloading) return "#F21E293B";
      if (PackSync.errorCount > 0) return "#F27F1D1D";
      return "#F20F3D3E";
    }
    border.color: {
      if (PackSync.downloading) return "#38BDF8";
      if (PackSync.errorCount > 0) return "#F87171";
      return "#2DD4BF";
    }
    border.width: 1

    RowLayout {
      id: pillRow
      anchors.fill: parent
      anchors.leftMargin: 12
      anchors.rightMargin: 10
      spacing: 8

      BusyIndicator {
        visible: PackSync.downloading
        running: visible
        Layout.preferredWidth: 20
        Layout.preferredHeight: 20
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 1

        Text {
          Layout.fillWidth: true
          color: "#FFFFFF"
          font.pixelSize: 13
          font.bold: true
          elide: Text.ElideRight
          text: {
            if (PackSync.downloading) {
              const total = Math.max(1, PackSync.tasks.length);
              const cur = Math.min(total, PackSync.completedCount + 1);
              return Lua.tr("PackSyncDownloadingPill")
                .arg(cur).arg(total).arg(PackSync.activePackTitle || PackSync.activePackName);
            }
            if (PackSync.errorCount > 0) {
              return Lua.tr("PackSyncErrorPill").arg(PackSync.errorCount);
            }
            if (PackSync.coreChanged) {
              return Lua.tr("PackSyncCoreChangedPill");
            }
            return Lua.tr("PackSyncDonePill").arg(Math.max(1, Object.keys(PackSync.downloadedNames || {}).length || PackSync.completedCount));
          }
        }

        Text {
          visible: text !== ""
          Layout.fillWidth: true
          color: "#CBD5E1"
          font.pixelSize: 11
          elide: Text.ElideRight
          text: {
            if (PackSync.downloading) return PackSync.activeProgressText;
            if (!PackSync.coreChanged && PackSync.pendingReconnect && PackSync.inStartedGame) {
              return Lua.tr("PackSyncWaitGameOver");
            }
            return "";
          }
        }
      }

      Button {
        visible: PackSync.tasks.length > 0
        Layout.preferredHeight: 28
        font.pixelSize: 12
        text: Lua.tr("PackSyncDetails")
        onClicked: detailPopup.open()
      }

      Button {
        visible: !PackSync.downloading && PackSync.errorCount > 0
        Layout.preferredHeight: 28
        font.pixelSize: 12
        text: Lua.tr("PackSyncRetryFailed")
        onClicked: PackSync.retryFailed()
      }

      Button {
        visible: !PackSync.downloading && PackSync.pendingReconnect
          && (PackSync.coreChanged || !PackSync.inStartedGame)
        Layout.preferredHeight: 28
        font.pixelSize: 12
        highlighted: true
        text: PackSync.coreChanged
          ? Lua.tr("PackSyncRestartApply")
          : Lua.tr("PackSyncReconnectApply")
        onClicked: PackSync.applyDownloadedPacks()
      }

      ToolButton {
        visible: !PackSync.downloading
        Layout.preferredWidth: 26
        Layout.preferredHeight: 26
        text: "×"
        font.pixelSize: 16
        contentItem: Text {
          text: parent.text
          font: parent.font
          color: "#E2E8F0"
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
        onClicked: PackSync.dismissBar()
      }
    }
  }

  Popup {
    id: detailPopup
    parent: Overlay.overlay
    modal: true
    anchors.centerIn: parent
    width: Math.min(580, Config.winWidth * 0.9)
    height: Math.min(460, Config.winHeight * 0.85)
    padding: 14
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
      color: "#FAFAFB"
      radius: 10
      border.color: "#D4D4DC"
      border.width: 1
    }

    contentItem: ColumnLayout {
      spacing: 10

      RowLayout {
        Layout.fillWidth: true

        Text {
          Layout.fillWidth: true
          text: Lua.tr("PackSyncDetails") + " (" + PackSync.tasks.length + ")"
          font.pixelSize: 16
          font.bold: true
          color: "#1D1D1F"
        }

        Button {
          visible: !PackSync.downloading && PackSync.errorCount > 0
          text: Lua.tr("PackSyncRetryFailed")
          font.pixelSize: 12
          onClicked: PackSync.retryFailed()
        }

        Button {
          visible: !PackSync.downloading && PackSync.pendingReconnect
            && (PackSync.coreChanged || !PackSync.inStartedGame)
          text: PackSync.coreChanged
            ? Lua.tr("PackSyncRestartApply")
            : Lua.tr("PackSyncReconnectApply")
          highlighted: true
          font.pixelSize: 12
          onClicked: {
            detailPopup.close();
            PackSync.applyDownloadedPacks();
          }
        }
      }

      ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: PackSync.tasks
        ScrollBar.vertical: W.CommonScrollBar {}

        delegate: Rectangle {
          required property var modelData
          required property int index
          width: ListView.view.width - 8
          implicitHeight: rowCol.implicitHeight + 14
          radius: 8
          color: "#FFFFFF"
          border.color: modelData.status === "downloading" ? "#38BDF8"
            : (modelData.status === "error" ? "#FCA5A5" : "#E4E4E8")
          border.width: 1

          ColumnLayout {
            id: rowCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: 8
            spacing: 4

            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              Text {
                Layout.fillWidth: true
                text: modelData.title + (modelData.title !== modelData.name ? " (" + modelData.name + ")" : "")
                font.pixelSize: 14
                font.bold: true
                color: "#1D1D1F"
                elide: Text.ElideRight
              }

              Rectangle {
                Layout.preferredHeight: 20
                Layout.preferredWidth: stTxt.implicitWidth + 12
                radius: 10
                color: PackSync.statusColor(modelData.status === "done" ? "downloaded" : modelData.status)

                Text {
                  id: stTxt
                  anchors.centerIn: parent
                  text: PackSync.statusLabel(modelData.status === "done" ? "downloaded" : modelData.status)
                  font.pixelSize: 11
                  font.bold: true
                  color: "#FFFFFF"
                }
              }

              Button {
                visible: !PackSync.downloading && modelData.status === "error" && modelData.canRemoveRepair
                Layout.preferredHeight: 24
                font.pixelSize: 11
                text: qsTr("Fix")
                onClicked: PackSync.repairTask(modelData.name)
              }
            }

            Text {
              visible: (modelData.summary || "") !== ""
              Layout.fillWidth: true
              text: modelData.summary || ""
              font.pixelSize: 12
              color: "#52525B"
              wrapMode: Text.WordWrap
            }

            Text {
              visible: modelData.status === "downloading" && PackSync.activeProgressText !== ""
              Layout.fillWidth: true
              text: PackSync.activeProgressText
              font.pixelSize: 12
              color: "#0284C7"
            }

            Text {
              visible: modelData.status === "error"
              Layout.fillWidth: true
              text: (modelData.repairMsg ? modelData.repairMsg + " — " : "") + (modelData.errorMsg || "")
              font.pixelSize: 12
              color: "#DC2626"
              wrapMode: Text.WordWrap
            }
          }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Text {
          visible: !PackSync.downloading && PackSync.pendingReconnect && PackSync.inStartedGame && !PackSync.coreChanged
          Layout.fillWidth: true
          text: Lua.tr("PackSyncWaitGameOver")
          font.pixelSize: 12
          color: "#B45309"
        }
        Item { Layout.fillWidth: true }
        Button {
          text: Lua.tr("PackSyncClose")
          onClicked: detailPopup.close()
        }
      }
    }
  }
}
