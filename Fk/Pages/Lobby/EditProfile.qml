// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls

import Fk.Widgets as W
import Fk.Components.Common

Item {
  id: root
  anchors.fill: parent

  signal finish()

  function syncPackTab() {
    if (Config.serverPackSyncSupported) {
      if (settingsModel.count === 5) settingsModel.append({ name: "扩展包" });
    } else if (settingsModel.count === 6) {
      settingsModel.remove(5);
    }
  }

  Component.onCompleted: syncPackTab()

  Connections {
    target: Config
    function onServerPackSyncSupportedChanged() { root.syncPackTab(); }
  }

  W.SideBarSwitcher {
    id: bar
    width: 200
    height: parent.height
    model: ListModel {
      id: settingsModel
      ListElement { name: "Userinfo Settings" }
      ListElement { name: "BG Settings" }
      ListElement { name: "Audio Settings" }
      ListElement { name: "Control Settings" }
      ListElement { name: "UI settings" }
      // 支持扩展包同步时动态添加“扩展包”标签
    }
  }

  SwipeView {
    width: root.width - bar.width - 16
    x: bar.width + 16
    height: root.height
    interactive: false
    orientation: Qt.Vertical
    currentIndex: bar.currentIndex
    UserInfo {}
    BGSetting {}
    AudioSetting {}
    ControlSetting {}
    UISetting {}
    ServerPackSettings {
      onAboutToDownload: root.finish()
    }
  }
}
