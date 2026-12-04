// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls

import Fk
import Fk.Components.Common
import Fk.Widgets as W

Item {
  id: root
  anchors.fill: parent

  signal finish()

  function syncServerPackTab() {
    const hasTab = settingsModel.count > 5;
    if (Config.serverPackSyncSupported && !hasTab) {
      settingsModel.append({ name: "Server Packs" });
    } else if (!Config.serverPackSyncSupported && hasTab) {
      if (bar.currentIndex >= 5) bar.currentIndex = 0;
      settingsModel.remove(5);
    }
  }

  Connections {
    target: Config
    function onServerPackSyncSupportedChanged() {
      root.syncServerPackTab();
    }
  }

  Component.onCompleted: syncServerPackTab()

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
    }
  }

  SwipeView {
    width: root.width - bar.width - 16
    x: bar.width + 16
    height: root.height
    clip: true
    interactive: false
    orientation: Qt.Vertical
    currentIndex: bar.currentIndex
    UserInfo {}
    BGSetting {}
    AudioSetting {}
    ControlSetting {}
    UISetting {}
    Loader {
      active: Config.serverPackSyncSupported
      sourceComponent: Component {
        ServerPackSettings {}
      }
    }
  }
}
