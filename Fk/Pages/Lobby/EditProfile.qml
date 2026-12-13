// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import Fk
import Fk.Components.Common
import Fk.Components.Settings as S

Rectangle {
  id: root
  signal finish()
  property bool roomMode: false
  property int currentIndex: roomMode ? 2 : 0
  readonly property var labels: [
    Lua.tr("Userinfo Settings"), Lua.tr("BG Settings"), Lua.tr("Audio Settings"),
    Lua.tr("Control Settings"), Lua.tr("UI settings"), PackSync.tr("Server Packs")
  ]
  readonly property var icons: ["profile", "image", "audio", "game", "grid", "box"]
  readonly property bool compact: width < 760
  color: S.Theme.paper
  clip: true

  Connections {
    target: Config
    function onServerPackSyncSupportedChanged() {
      if (!Config.serverPackSyncSupported && root.currentIndex === 5)
        root.currentIndex = root.roomMode ? 2 : 0
    }
  }

  Rectangle {
    id: sidebar
    S.Reveal { id: restyle; view: sidebar }
    Connections {
      target: Config
      function onPlayerStyleChanged() { restyle.play() }
    }
    width: root.compact ? 64 : Math.min(232, Math.round(root.width * 0.214))
    height: parent.height
    gradient: Gradient {
      GradientStop { position: 0; color: S.Theme.nav }
      GradientStop { position: 1; color: S.Theme.base }
    }
    S.Scene {
      anchors.bottom: parent.bottom
      width: parent.width
      height: width * 152 / 212
      spread: 1
      opacity: navColumn.height + nav.y > y + 40 ? 0.25 : 0.83
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          GradientStop { position: 0; color: S.Theme.base }
          GradientStop { position: 0.78; color: "transparent" }
        }
      }
    }
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      y: 23
      spacing: 10
      S.Icon { name: S.Theme.current.symbol; size: 31; color: S.Theme.lightGold }
      Text {
        visible: !root.compact
        anchors.verticalCenter: parent.verticalCenter
        text: Lua.tr("Player settings")
        width: Math.min(implicitWidth, sidebar.width - 64)
        color: S.Theme.lightGold
        font.pixelSize: 21
        minimumPixelSize: 14
        fontSizeMode: Text.HorizontalFit
        font.letterSpacing: 1
        font.weight: Font.DemiBold
      }
    }
    Rectangle {
      x: 18
      y: 74
      width: parent.width - 36
      height: 1
      color: Qt.alpha(S.Theme.lightGold, 0.28)
      Rectangle {
        anchors.centerIn: parent
        width: 5
        height: 5
        rotation: 45
        color: S.Theme.lightGold
      }
    }
    Flickable {
      id: nav
      anchors.fill: parent
      anchors.topMargin: 94
      anchors.bottomMargin: 10
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      contentHeight: navColumn.height
      contentWidth: width
      Column {
        id: navColumn
        x: root.compact ? 6 : 12
        width: parent.width - 2 * x
        spacing: 6
        Repeater {
          model: root.labels.length
          Basic.AbstractButton {
            id: tab
            required property int index
            readonly property bool selected: root.currentIndex === index
            readonly property color ink: selected ? S.Theme.lightGold : hovered ? "white" : S.Theme.mist
            visible: (index !== 5 || Config.serverPackSyncSupported)
                && (!root.roomMode || index === 2 || index === 3 || index === 5)
            width: parent.width
            height: Math.max(43, Math.min(52, (nav.height - 30) / 6))
            hoverEnabled: true
            objectName: "settingsTab" + index
            text: root.labels[index]
            Accessible.role: Accessible.PageTab
            Accessible.selected: selected
            Basic.ToolTip.visible: hovered && (root.compact || navText.truncated)
            Basic.ToolTip.text: text
            onClicked: root.currentIndex = index
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
              radius: S.Theme.smallRadius
              color: tab.selected ? S.Theme.active : tab.hovered ? Qt.alpha(S.Theme.mist, 0.13) : "transparent"
              Behavior on color { enabled: S.Theme.animated; ColorAnimation { duration: 120 } }
              border.width: tab.visualFocus || tab.selected ? 1 : 0
              border.color: tab.visualFocus ? S.Theme.lightGold : Qt.alpha(S.Theme.lightGold, 0.38)
              Rectangle {
                visible: tab.selected
                width: 3
                height: 22
                radius: 1
                color: S.Theme.lightGold
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            contentItem: RowLayout {
              spacing: 12
              S.Icon {
                Layout.leftMargin: root.compact ? 0 : 14
                Layout.alignment: Qt.AlignCenter
                size: 20
                name: root.icons[tab.index]
                color: tab.ink
              }
              Text {
                id: navText
                Layout.fillWidth: true
                Layout.rightMargin: 6
                visible: !root.compact
                text: tab.text
                font.pixelSize: 15
                font.weight: tab.selected ? Font.DemiBold : Font.Normal
                color: tab.ink
                elide: Text.ElideRight
              }
            }
          }
        }
      }
    }
  }

  RowLayout {
    id: header
    anchors.left: sidebar.right
    anchors.right: parent.right
    anchors.margins: root.compact ? 12 : 26
    height: root.height < 545 ? 64 : 76
    spacing: 14
    Text {
      text: root.labels[root.currentIndex]
      color: S.Theme.ink
      font.pixelSize: 23
      font.weight: Font.DemiBold
      font.letterSpacing: 1
    }
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: 1
      color: S.Theme.outline
      Rectangle {
        y: -2
        width: 5
        height: 5
        color: S.Theme.gold
        rotation: 45
      }
    }
    S.Button {
      objectName: "closeSettings"
      symbol: "close"
      flat: true
      hint: Lua.tr("Close")
      accent: S.Theme.muted
      onClicked: root.finish()
    }
  }

  // Load each page on first visit. Keep its selection and scroll position until close.
  StackLayout {
    id: stack
    anchors.left: sidebar.right
    anchors.right: parent.right
    anchors.top: header.bottom
    anchors.bottom: parent.bottom
    currentIndex: root.currentIndex
    onCurrentIndexChanged: if (transitionIn) transitionIn.play()
    S.Reveal { id: transitionIn; view: stack }

    component TabPage: Loader {
      property bool visited: false
      active: root.visible && visited
      // Mark visits from selection, before the loader creates its item.
      StackLayout.onIsCurrentItemChanged: if (StackLayout.isCurrentItem) visited = true
      Component.onCompleted: if (StackLayout.isCurrentItem) visited = true
    }
    TabPage { sourceComponent: UserInfo {} }
    TabPage { sourceComponent: BGSetting {} }
    TabPage { sourceComponent: AudioSetting {} }
    TabPage { sourceComponent: ControlSetting {} }
    TabPage { sourceComponent: UISetting {} }
    TabPage {
      sourceComponent: Config.serverPackSyncSupported ? packs : null
      Component { id: packs; ServerPackSettings {} }
    }
  }
}
