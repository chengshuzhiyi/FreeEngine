// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import QtQuick.Dialogs
import "../../Files" as Files
import Fk
import Fk.Components.Settings as S

S.Page {
  id: page
  readonly property string images: "Images (*.jpg *.jpeg *.png *.webp)"
  readonly property string backgrounds: "媒体文件 (*.png *.jpg *.jpeg *.webp *.gif *.mp4 *.webm *.mov *.mkv *.avi)"
  readonly property var media: [
    { key: "lobbyBg", title: "Lobby BG", path: "/image/background", filter: backgrounds },
    { key: "roomBg", title: "Room BG", path: "/image/gamebg", filter: backgrounds },
    { key: "splashImg", title: "Splash Image", path: "/image/splash", filter: images },
    { key: "ladyImg", title: "Poster Girl", path: "/image/lady", filter: images },
    { key: "bgmFile", title: "Game BGM", path: "/audio/system/bgm.mp3", filter: "Music (*.mp3 *.ogg *.wav *.m4a *.flac *.aac)" }
  ]

  Files.Picker {
    id: picker
    nativeDialog: dialog
    purpose: dialog.configKey
    onChosen: (file) => {
      const key = dialog.configKey;
      const background = key === "lobbyBg" || key === "roomBg" || key === "splashImg";
      const selected = file.toString();
      if (background && (Qt.platform.os === "android" || Qt.platform.os === "ios")) {
        if (typeof Backend.importBackground === "function") {
          Config.importingBackground = true;
          Backend.importBackground(key, selected, Config[key]);
          return;
        }
        if (selected.startsWith("content:")) {
          App.showToast("请更新客户端后再导入手机背景");
          return;
        }
      }
      Config[key] = selected;
      if (background) Config.saveConf();
    }
    onFailed: (message) => App.showToast(message)
  }
  FileDialog {
    id: dialog
    property string configKey: ""
  }

  GridLayout {
    id: grid
    Layout.fillWidth: true
    columns: page.bodyWidth >= 630 ? 2 : 1
    columnSpacing: 14
    rowSpacing: 14

    Repeater {
      model: page.media
      S.Panel {
        id: card
        required property var modelData
        readonly property string file: Config[modelData.key]
        readonly property string original: Cpp.path + modelData.path
        readonly property bool music: modelData.key === "bgmFile"
        readonly property bool video: /\.mp4$/i.test(file)
        readonly property bool poster: modelData.key === "ladyImg"
        Layout.preferredWidth: 1
        padding: 12
        gap: 10

        Rectangle {
          Layout.fillWidth: true
          implicitHeight: Math.max(96, Math.min(152, page.height * 0.285))
          color: card.music ? S.Theme.nav : S.Theme.wash
          radius: 5
          clip: true
          Image {
            id: preview
            anchors.fill: parent
            visible: !card.video && !card.music
            asynchronous: true
            source: card.video || card.music ? "" : card.file
            sourceSize.width: 710
            fillMode: card.poster ? Image.PreserveAspectFit : Image.PreserveAspectCrop
          }
          S.Icon {
            visible: card.video || preview.status === Image.Error
            name: "image"
            anchors.centerIn: parent
            size: 32
          }
          Row {
            visible: card.music
            anchors.centerIn: parent
            spacing: 4
            Repeater {
              model: card.music ? [9,16,12,23,34,19,43,31,16,25,48,66,33,52,29,18,39,50,59,27,42,18,23,13,35,27,12,18,9] : []
              Rectangle {
                required property int modelData
                anchors.verticalCenter: parent.verticalCenter
                width: 4
                height: modelData
                radius: 2
                color: modelData > 40 ? S.Theme.lightGold : S.Theme.mist
              }
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Text {
              Layout.fillWidth: true
              text: Lua.tr(card.modelData.title)
              font.pixelSize: 15
              font.weight: Font.DemiBold
              color: S.Theme.ink
              elide: Text.ElideRight
            }
            Text {
              Layout.fillWidth: true
              text: {
                if (card.file === card.original) return Lua.tr("default")
                const filename = card.file.split("/").pop()
                try { return decodeURIComponent(filename) } catch (e) { return filename }
              }
              textFormat: Text.PlainText
              elide: Text.ElideMiddle
              font.pixelSize: 12
              color: S.Theme.muted
              Basic.ToolTip.visible: fileHover.hovered
              Basic.ToolTip.text: card.file
              HoverHandler { id: fileHover }
            }
          }
          S.Button {
            objectName: "reset_" + card.modelData.key
            compact: true
            flat: true
            symbol: "reset"
            hint: Lua.tr("Restore default")
            enabled: card.file !== card.original
            onClicked: Config[card.modelData.key] = card.original
          }
          S.Button {
            compact: true
            enabled: !Config.importingBackground
            text: Lua.tr("Browse")
            onClicked: {
              dialog.configKey = card.modelData.key
              dialog.title = Lua.tr(card.modelData.title)
              dialog.nameFilters = [card.modelData.filter]
              picker.open()
            }
          }
        }
      }
    }
  }
}
