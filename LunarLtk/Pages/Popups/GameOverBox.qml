// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import Fk
import Fk.Components.Common

import LunarLtk.Models.Popups

GraphicsBox {
  id: root

  required property GameOverModel dataModel

  property bool summaryShown: true
  property var columnWidths: [64, 80, 56, 56, 56, 56, 56, 56, 56, 120]
  property int totalTableWidth: 760
  readonly property int maxBoxWidth: Math.max(400, (parent ? parent.width : Config.winWidth) - 40)
  readonly property int maxTableHeight: Math.max(170, (parent ? parent.height : Config.winHeight) - 180)

  title.text: dataModel.titleText
  width: summaryShown ? Math.min(Math.max(780, totalTableWidth + 40), maxBoxWidth) : 400
  height: queryResultList.height + 96

  TextMetrics {
    id: cellMetrics
    font.pixelSize: 20
  }

  TextMetrics {
    id: headerMetrics
    font.pixelSize: 20
    font.bold: true
  }

  function recalcColumnWidths() {
    const tm = root.dataModel ? root.dataModel.tableModel : null;
    if (!tm) return;
    const keys = [
      "general", "scname", "win", "role",
      "turn", "recover", "damage", "damaged", "kill", "honor",
    ];
    const minWidths = [56, 64, 52, 52, 48, 48, 52, 52, 48, 80];
    const maxWidths = [200, 180, 100, 120, 90, 90, 110, 110, 90, 420];
    const widths = minWidths.slice();
    const rowCount = typeof tm.rowCount === "number" ? tm.rowCount : 0;

    for (let r = 0; r < rowCount; r++) {
      let row = null;
      if (typeof tm.getRow === "function") {
        row = tm.getRow(r);
      } else if (tm.rows && r < tm.rows.length) {
        row = tm.rows[r];
      }
      if (!row) continue;

      const metrics = (r === 0) ? headerMetrics : cellMetrics;
      for (let c = 0; c < keys.length; c++) {
        const raw = row[keys[c]];
        if (raw === undefined || raw === null) continue;
        const plain = String(raw).replace(/<[^>]*>/g, "");
        if (!plain) continue;
        metrics.text = plain;
        const w = Math.ceil(Math.max(metrics.width, metrics.advanceWidth)) + 14;
        if (w > widths[c]) {
          widths[c] = Math.min(w, maxWidths[c]);
        }
      }
    }

    let total = 0;
    for (let c = 0; c < widths.length; c++) {
      total += widths[c];
    }
    total += Math.max(0, widths.length - 1) * queryResultList.columnSpacing;

    root.columnWidths = widths;
    root.totalTableWidth = total;
    queryResultList.forceLayout();
  }

  Connections {
    target: root.dataModel
    function onSummaryReady() {
      root.recalcColumnWidths();
    }
  }

  onSummaryShownChanged: {
    if (summaryShown) {
      Qt.callLater(() => queryResultList.forceLayout());
    }
  }

  Component.onCompleted: {
    recalcColumnWidths();
    Qt.callLater(recalcColumnWidths);
  }

  TableView {
    id: queryResultList
    anchors.horizontalCenter: parent.horizontalCenter
    width: Math.min(root.totalTableWidth, parent.width - 30)
    height: parent.summaryShown
      ? Math.min(Math.max(1, root.dataModel.tableModel.rowCount) * 34, root.maxTableHeight)
      : 0
    y: root.title.height + 10
    clip: true
    columnSpacing: 12
    pressDelay: 500
    boundsBehavior: Flickable.StopAtBounds

    rowHeightProvider: () => 34
    columnWidthProvider: (col) => {
      if (col >= 0 && col < root.columnWidths.length) {
        return root.columnWidths[col];
      }
      return 60;
    }

    model: root.dataModel.tableModel

    delegate: Text {
      required property string display
      required property int column

      text: display
      color: "#E4D5A0"
      font.pixelSize: 20
      verticalAlignment: Text.AlignVCenter
      horizontalAlignment: column === 9 ? Text.AlignLeft : Text.AlignHCenter
      elide: Text.ElideRight
      clip: true
    }
  }

  ToolButton {
    text: (parent.summaryShown ? "➖" : "➕")
    onClicked: {
      parent.summaryShown = !parent.summaryShown
    }
    anchors.top: parent.top
    anchors.right: parent.right
  }

  RowLayout {
    id: body
    anchors.right: parent.right
    anchors.rightMargin: parent.summaryShown ? 15 : parent.width / 2 - 15 - bkmBtn.width - repBtn.width / 2
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 10
    width: parent.width
    spacing: 15

    Item { Layout.fillWidth: true }
    MetroButton {
      text: Lua.tr("Continue Game")
      visible: root.dataModel.canContinue
      onClicked: root.dataModel.continueGame(root)
    }

    MetroButton {
      text: Lua.tr("Back To Room")
      visible: root.dataModel.canBackToRoom
      onClicked: root.dataModel.backToRoom(root)
    }

    MetroButton {
      text: Lua.tr("Back To Lobby")
      onClicked: root.dataModel.backToLobby(root)
    }

    MetroButton {
      id: repBtn
      text: Lua.tr("Save Replay")
      visible: root.dataModel.canSaveReplay ?? false
      onClicked: root.dataModel.saveReplay(root)
    }

    MetroButton {
      id: bkmBtn
      text: Lua.tr("Bookmark Replay")
      visible: root.dataModel.canBookmarkReplay ?? false
      onClicked: root.dataModel.bookmarkReplay(root)
    }
  }
}
