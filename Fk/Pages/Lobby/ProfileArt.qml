// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Fk
import Fk.Components.Settings as S

Rectangle {
  id: root
  required property string general
  // Only ids in the local library may provide artwork. Never load a remote player's path.
  readonly property bool known: general !== "" && !!Lua.fn("function(g) return Fk.generals[g] ~= nil end")(general)
  color: S.Theme.nav
  clip: true
  Image {
    anchors.fill: parent
    source: S.Theme.panorama
    fillMode: Image.PreserveAspectCrop
  }
  Image {
    id: original
    anchors.fill: parent
    source: root.known ? SkinBank.getGeneralPicture(root.general) : ""
    fillMode: Image.PreserveAspectCrop
    verticalAlignment: Image.AlignTop
    asynchronous: true
  }
  Rectangle {
    anchors.bottom: parent.bottom
    width: parent.width
    height: Math.min(115, parent.height * 0.6)
    gradient: Gradient {
      GradientStop { position: 0; color: "transparent" }
      GradientStop { position: 1; color: S.Theme.base }
    }
  }
  Column {
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: 14
    spacing: 3
    Text {
      width: parent.width
      text: Lua.tr(root.general)
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: "#fff8ec"
      font.pixelSize: 21
      font.weight: Font.DemiBold
    }
    Text {
      width: parent.width
      text: !root.known || original.status === Image.Error ? Lua.tr("Art unavailable locally") : Lua.tr("Original art")
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: S.Theme.lightGold
      font.pixelSize: 13
    }
  }
  Rectangle {
    anchors.fill: parent
    anchors.margins: 5
    border.color: Qt.alpha(S.Theme.lightGold, 0.6)
    color: "transparent"
  }
}
