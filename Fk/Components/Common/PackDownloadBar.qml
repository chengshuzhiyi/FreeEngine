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

  // 位于 RootPage 逻辑坐标系（1200x540），已自动随 Config.winScale 等比缩放
  Rectangle {
    id: pill
    visible: root.barVisible
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: 16
    anchors.bottomMargin: 64
    width: Math.min(parent.width - 32, 390)
    height: pillCol.implicitHeight + 20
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

    // 防止点击悬浮条穿透到下层控件
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
    }

    ColumnLayout {
      id: pillCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: 12
      anchors.rightMargin: 10
      spacing: 8

      // 第一行：状态指示 + 标题 + 关闭按钮
      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        BusyIndicator {
          visible: PackSync.downloading
          running: visible
          Layout.preferredWidth: 20
          Layout.preferredHeight: 20
          Layout.minimumWidth: 20
          Layout.minimumHeight: 20
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2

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
                return PackSync.tr("PackSyncDownloadingPill")
                  .arg(cur).arg(total).arg(PackSync.activePackTitle || PackSync.activePackName);
              }
              if (PackSync.errorCount > 0) {
                return PackSync.tr("PackSyncErrorPill").arg(PackSync.errorCount);
              }
              if (PackSync.coreChanged) {
                return PackSync.tr("PackSyncCoreChangedPill");
              }
              const cnt = Object.keys(PackSync.downloadedNames || {}).length || PackSync.completedCount;
              if (cnt === 0 && (PackSync.unlistedDisabledCount > 0 || PackSync.unlistedReenabledCount > 0)) {
                return PackSync.tr("PackSyncServerSwitchedPill");
              }
              return PackSync.tr("PackSyncDonePill").arg(Math.max(1, cnt));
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
                return PackSync.tr("PackSyncWaitGameOver");
              }
              return "";
            }
          }
        }

        Rectangle {
          visible: !PackSync.downloading
          Layout.preferredWidth: 28
          Layout.preferredHeight: 28
          Layout.minimumWidth: 28
          Layout.minimumHeight: 28
          radius: 6
          color: closePillHover.hovered ? "#33FFFFFF" : "transparent"

          Text {
            anchors.centerIn: parent
            text: "×"
            font.pixelSize: 18
            color: "#E2E8F0"
          }

          HoverHandler {
            id: closePillHover
            cursorShape: Qt.PointingHandCursor
          }
          MouseArea {
            anchors.fill: parent
            onClicked: PackSync.dismissBar()
          }
        }
      }

      // 第二行：独立操作按钮区（绝不与标题争抢宽度，PC/安卓触控均清晰可点）
      Flow {
        Layout.fillWidth: true
        layoutDirection: Qt.RightToLeft
        spacing: 8

        PackActionButton {
          visible: !PackSync.downloading && PackSync.pendingReconnect
            && (PackSync.coreChanged || !PackSync.inStartedGame)
          compact: true
          primary: true
          accentColor: "#0D9488"
          text: PackSync.coreChanged ? PackSync.tr("PackSyncQuitGame") : PackSync.tr("PackSyncReturnLobby")
          onClicked: PackSync.applyDownloadedPacks()
        }

        PackActionButton {
          visible: !PackSync.downloading && PackSync.errorCount > 0
          compact: true
          primary: true
          accentColor: "#DC2626"
          text: PackSync.tr("PackSyncRetryFailed")
          onClicked: PackSync.retryFailed()
        }

        PackActionButton {
          visible: PackSync.tasks.length > 0
          compact: true
          dark: true
          text: PackSync.tr("PackSyncDetails")
          onClicked: detailPopup.open()
        }
      }
    }
  }

  // 下载详情弹窗：采用与 W.PopupLoader 一致的 Config.winScale 等比缩放方案，确保双端尺寸完全一致
  Popup {
    id: detailPopup
    parent: Overlay.overlay
    modal: true
    anchors.centerIn: parent
    padding: 0
    clip: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    readonly property real uiScale: Config.winScale > 0 ? Config.winScale : 1
    readonly property real logicalW: Math.min(640, Math.max(440, (Config.winWidth / uiScale) * 0.86))
    readonly property real logicalH: Math.min(460, Math.max(300, (Config.winHeight / uiScale) * 0.84))
    width: logicalW * uiScale
    height: logicalH * uiScale

    background: Rectangle {
      color: "#FAFAFB"
      radius: 10 * detailPopup.uiScale
      border.color: "#D4D4DC"
      border.width: Math.max(1, detailPopup.uiScale)
    }

    Item {
      anchors.centerIn: parent
      width: parent.width / detailPopup.uiScale
      height: parent.height / detailPopup.uiScale
      scale: detailPopup.uiScale
      clip: true

      ColumnLayout {
          anchors.fill: parent
          anchors.margins: 16
          spacing: 10

          RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
              Layout.fillWidth: true
              text: PackSync.tr("PackSyncDetails") + " (" + PackSync.tasks.length + ")"
              font.pixelSize: 16
              font.bold: true
              color: "#1D1D1F"
              elide: Text.ElideRight
            }

            Rectangle {
              Layout.preferredWidth: 30
              Layout.preferredHeight: 30
              Layout.minimumWidth: 30
              Layout.minimumHeight: 30
              radius: 15
              color: closeDetailHover.hovered ? "#EAEAEF" : "transparent"

              Text {
                anchors.centerIn: parent
                text: "×"
                font.pixelSize: 20
                color: "#52525B"
              }

              HoverHandler {
                id: closeDetailHover
                cursorShape: Qt.PointingHandCursor
              }
              MouseArea {
                anchors.fill: parent
                onClicked: detailPopup.close()
              }
            }
          }

          ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 100
            clip: true
            spacing: 8
            model: PackSync.tasks
            ScrollBar.vertical: W.CommonScrollBar {}

            delegate: Rectangle {
              required property var modelData
              required property int index
              width: ListView.view.width - 10
              implicitHeight: rowCol.implicitHeight + 16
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
                anchors.margins: 10
                spacing: 5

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
                    Layout.preferredHeight: 22
                    Layout.preferredWidth: stTxt.implicitWidth + 14
                    Layout.minimumWidth: stTxt.implicitWidth + 14
                    radius: 11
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

                  PackActionButton {
                    visible: !PackSync.downloading && modelData.status === "error" && modelData.canRemoveRepair
                    compact: true
                    primary: true
                    accentColor: "#D97706"
                    text: PackSync.tr("PackSyncFix")
                    Layout.preferredWidth: implicitWidth
                    Layout.minimumWidth: implicitWidth
                    Layout.preferredHeight: implicitHeight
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
            spacing: 10

            Text {
              visible: !PackSync.downloading && PackSync.pendingReconnect && PackSync.inStartedGame && !PackSync.coreChanged
              Layout.fillWidth: true
              text: PackSync.tr("PackSyncWaitGameOver")
              font.pixelSize: 12
              color: "#B45309"
              wrapMode: Text.WordWrap
            }

            Item {
              visible: !(!PackSync.downloading && PackSync.pendingReconnect && PackSync.inStartedGame && !PackSync.coreChanged)
              Layout.fillWidth: true
            }

            PackActionButton {
              visible: !PackSync.downloading && PackSync.errorCount > 0
              primary: true
              accentColor: "#DC2626"
              text: PackSync.tr("PackSyncRetryFailed")
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: PackSync.retryFailed()
            }

            PackActionButton {
              visible: !PackSync.downloading && PackSync.pendingReconnect
                && (PackSync.coreChanged || !PackSync.inStartedGame)
              primary: true
              accentColor: "#0D9488"
              text: PackSync.coreChanged ? PackSync.tr("PackSyncQuitGame") : PackSync.tr("PackSyncReturnLobby")
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: {
                detailPopup.close();
                PackSync.applyDownloadedPacks();
              }
            }

            PackActionButton {
              text: PackSync.tr("PackSyncClose")
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: detailPopup.close()
            }
          }
        }
      }
    }
  }
