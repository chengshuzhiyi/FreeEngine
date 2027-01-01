// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import Fk
import Fk.Components.Common
import Fk.Components.WaitingRoom
import Fk.Components.Settings as S

ColumnLayout {
  id: root
  required property bool avatars
  property bool artwork: false
  property bool saving: false
  property bool failed: false
  property bool localOnly: false
  signal cancelled()
  signal confirmed(string id)
  spacing: 12
  property int margin: width < 550 ? 12 : 26
  property string selected: avatars ? Cpp.self.avatar : Config.myTitleId
  readonly property var entries: avatars ? loadAvatars()
    : [{id: "", title: Lua.tr("(None)")}, ...Config.ownedTitles]

  function loadAvatars() {
    // Read names in a single Lua call, then filter locally while typing.
    const all = Lua.ev(`(function()
      local out = {}
      for _, name in ipairs(Fk.package_names) do
        local pkg = Fk.packages[name]
        if pkg and pkg.type == Package.GeneralPack then
          for _, g in ipairs(pkg.generals) do
            if not g.total_hidden then
              table.insert(out, { id = g.name, title = Fk:translate(g.name), pack = name })
            end
          end
        end
      end
      return out
    end)()`) || []
    return Array.from(all).filter(it => !Config.serverHiddenPacks.includes(it.pack)
        && (artwork || it.id.length <= 64))
  }

  RowLayout {
    Layout.fillWidth: true
    Layout.leftMargin: root.margin
    Layout.rightMargin: root.margin
    spacing: 10
    S.Button {
      objectName: "pickerBack"
      enabled: !root.saving
      symbol: "back"
      text: Lua.tr("Back")
      onClicked: root.cancelled()
    }
    S.Field {
      id: search
      objectName: "profileSearch"
      searchable: true
      placeholderText: root.avatars ? Lua.tr("Search by name or ID") : Lua.tr("Search")
      onTextChanged: grid.positionViewAtBeginning()
    }
    S.Button {
      id: favorites
      visible: root.avatars && Config.favoriteGenerals.length > 0
      checkable: true
      primary: checked
      text: Lua.tr("Favorite Generals")
      onClicked: grid.positionViewAtBeginning()
    }
  }
  Item {
    id: gallery
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.leftMargin: root.margin
    Layout.rightMargin: root.margin
    Loader {
      id: preview
      active: root.artwork
      width: active ? Math.min(gallery.width * 0.39, gallery.height * 0.85) : 0
      height: parent.height
      sourceComponent: ProfileArt { general: root.selected }
    }
    GridView {
      id: grid
      anchors.fill: parent
      anchors.leftMargin: root.artwork ? preview.width + 10 : -4
      anchors.rightMargin: -4
      enabled: !root.saving
      boundsBehavior: Flickable.StopAtBounds
      clip: true
      cellWidth: width / Math.max(1, Math.floor(width / (root.avatars ? 96 : 160)))
      cellHeight: root.avatars ? 112 : 68
      Basic.ScrollBar.vertical: Basic.ScrollBar {}
      model: {
        const term = search.text.trim().toLowerCase()
        return root.entries.filter(it => (!favorites.checked || Config.favoriteGenerals.includes(it.id))
            && (!term || it.id.toLowerCase().includes(term) || it.title.toLowerCase().includes(term)))
      }
      delegate: Item {
        id: tile
        required property var modelData
        width: grid.cellWidth
        height: grid.cellHeight
        Rectangle {
          objectName: "titleNewDot"
          visible: !root.avatars && Config.isNewTitle(tile.modelData.id)
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: 6
          width: 10; height: 10; radius: 5
          color: "#e5484d"
          border.color: "white"
          z: 3
        }
        Basic.AbstractButton {
          id: choice
          objectName: root.artwork ? "selectArt_" + tile.modelData.id : ""
          anchors.fill: parent
          anchors.margins: 4
          hoverEnabled: true
          readonly property bool chosen: root.selected === tile.modelData.id
          text: tile.modelData.title
          onClicked: {
            root.selected = tile.modelData.id
            if (root.avatars && !root.artwork) manual.text = root.selected
          }
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          background: Rectangle {
            color: choice.chosen || choice.hovered ? S.Theme.wash : S.Theme.panel
            radius: S.Theme.smallRadius
            border.color: choice.chosen ? S.Theme.jade : choice.visualFocus ? S.Theme.gold : S.Theme.rule
            border.width: choice.chosen || choice.visualFocus ? 2 : 1
          }
          contentItem: ColumnLayout {
            spacing: 4
            Loader {
              active: root.avatars
              visible: active
              Layout.alignment: Qt.AlignHCenter
              Layout.topMargin: 6
              sourceComponent: Avatar { general: tile.modelData.id }
            }
            Loader {
              active: !root.avatars && !!tile.modelData.id && !Config.hideAllTitles
              visible: active
              Layout.alignment: Qt.AlignCenter
              sourceComponent: TitleItem {
                title: "【" + tile.modelData.title + "】"
                style: tile.modelData.style || ""
              }
            }
            Text {
              visible: root.avatars || !tile.modelData.id || Config.hideAllTitles
              Layout.fillWidth: true
              Layout.leftMargin: 5
              Layout.rightMargin: 5
              Layout.bottomMargin: root.avatars ? 4 : 0
              horizontalAlignment: Text.AlignHCenter
              text: choice.text
              textFormat: Text.PlainText
              font.pixelSize: 13
              color: S.Theme.ink
              elide: Text.ElideRight
            }
          }
        }
      }
      Text {
        anchors.centerIn: parent
        visible: grid.count === 0
        text: Lua.tr("No matches")
        color: S.Theme.muted
        font.pixelSize: 15
      }
    }
  }
  Text {
    visible: root.artwork
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: root.failed ? Lua.tr("Could not save artwork. Please retry.")
        : Lua.tr(root.localOnly ? "Artwork saved on this device only." : "This artwork is visible to other players.")
    color: root.failed ? S.Theme.danger : S.Theme.muted
    font.pixelSize: 13
  }
  RowLayout {
    Layout.fillWidth: true
    Layout.leftMargin: root.margin
    Layout.rightMargin: root.margin
    Layout.bottomMargin: root.artwork ? 0 : 18
    spacing: 12
    S.Button {
      visible: root.artwork
      objectName: "resetArt"
      symbol: "reset"
      text: Lua.tr("Follow avatar")
      enabled: !root.saving
      onClicked: root.confirmed("")
    }
    Item { Layout.fillWidth: true; visible: root.artwork }
    Text {
      visible: root.avatars && !root.artwork
      text: Lua.tr("Avatar") + " ID"
      color: S.Theme.ink
      font.pixelSize: 14
    }
    S.Field {
      id: manual
      visible: root.avatars && !root.artwork
      objectName: "avatarId"
      maximumLength: 64
      text: Cpp.self.avatar
      placeholderText: Lua.tr("Enter avatar ID")
      onTextEdited: root.selected = text.trim()
    }
    Text {
      Layout.fillWidth: true
      visible: !root.avatars
      text: root.entries.find(it => it.id === root.selected)?.title || Lua.tr("(None)")
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: S.Theme.ink
      font.pixelSize: 15
    }
    S.Button {
      objectName: root.artwork ? "confirmArt" : "confirmProfile"
      primary: true
      text: root.artwork ? Lua.tr(root.saving ? "Updating…" : "Display on profile")
          : root.avatars ? Lua.tr("Update Avatar") : Lua.tr("Change title")
      enabled: root.artwork ? !!root.selected && !root.saving
          : root.avatars ? !!root.selected && root.selected !== Cpp.self.avatar
          : Config.titleServerSupported && !Config.titlePending && root.selected !== Config.myTitleId
      onClicked: root.confirmed(root.selected)
    }
  }
}
