// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Widgets as W

Item {
  id: root

  property var packs: []

  signal aboutToDownload()

  function refresh() {
    packs = Config.serverPackSyncSupported ? Config.missingServerPacks() : [];
  }

  function download(list) {
    if (!list || list.length === 0) return;
    aboutToDownload();
    App.enterNewPage(Qt.createComponent("Fk.Pages.Common", "PackageDownload"),
                     {
                       pendingSummary: list.map(p => ({ name: p.name, url: p.url, hash: p.hash })),
                       syncMode: true
                     });
  }

  Component.onCompleted: refresh()
  onVisibleChanged: if (visible) refresh()

  Connections {
    target: Config
    function onServerPackCatalogChanged() { root.refresh(); }
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 24
    spacing: 12

    Text {
      text: qsTr("服务器扩展包")
      font.pixelSize: 20
      font.bold: true
    }

    Text {
      Layout.fillWidth: true
      wrapMode: Text.WordWrap
      color: "#52525B"
      text: !Config.serverPackSyncSupported
        ? qsTr("该服务器不支持扩展包同步。")
        : (Config.serverPackCatalog.length === 0
            ? qsTr("连接服务器后，这里会显示服务器使用的扩展包。")
            : (root.packs.length === 0
                ? qsTr("服务器使用的扩展包均已安装。")
                : qsTr("以下扩展包在本机缺失或版本与服务器不一致，下载后需要重启客户端才能生效：")))
    }

    ListView {
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      spacing: 4
      model: root.packs

      delegate: Rectangle {
        required property var modelData

        width: ListView.view.width
        height: 44
        radius: 6
        color: "#F4F4F5"

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: 12
          anchors.rightMargin: 8
          spacing: 8

          Text {
            Layout.fillWidth: true
            text: modelData.name
            elide: Text.ElideRight
          }

          Text {
            text: modelData.outdated ? qsTr("版本不一致") : qsTr("未安装")
            color: modelData.outdated ? "#B87400" : "#C2410C"
            font.pixelSize: 12
          }

          Button {
            text: qsTr("下载")
            font.pixelSize: 12
            onClicked: root.download([modelData])
          }
        }
      }
    }

    RowLayout {
      Layout.fillWidth: true
      Item { Layout.fillWidth: true }

      Button {
        text: qsTr("下载全部")
        enabled: root.packs.length > 0
        onClicked: root.download(root.packs)
      }
    }
  }
}
