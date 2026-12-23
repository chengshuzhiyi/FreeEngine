// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls

import Fk

Item {
  id: root
  anchors.fill: parent

  signal finish()

  Rectangle {
    anchors.fill: parent
    color: "#f5f7fa"
    radius: 6
  }

  Loader {
    anchors.fill: parent
    anchors.margins: 14
    active: true
    source: Backend.exists("packages/fox_titles/qml/TitleGallery.qml") ? Cpp.path + "/packages/fox_titles/qml/TitleGallery.qml" : ""
    Label {
      anchors.centerIn: parent
      visible: parent.active && (parent.status === Loader.Null || parent.status === Loader.Error)
      text: Lua.tr("No titles yet")
    }
  }
}
