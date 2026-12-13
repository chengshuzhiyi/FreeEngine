// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic

Flickable {
  id: page
  default property alias sections: body.data
  property int margin: width < 550 ? 12 : 26
  readonly property real bodyWidth: Math.max(0, Math.min(1000, width - margin * 2))
  clip: true
  contentWidth: width
  contentHeight: body.implicitHeight + 24
  flickableDirection: Flickable.VerticalFlick
  boundsBehavior: Flickable.StopAtBounds
  Basic.ScrollBar.vertical: Basic.ScrollBar { width: 9 }

  ColumnLayout {
    id: body
    y: 2
    width: page.bodyWidth
    anchors.horizontalCenter: parent.horizontalCenter
    spacing: 14
  }

  // Keep keyboard navigation usable in the shorter, in-game settings window.
  Connections {
    target: page.Window.window
    enabled: page.visible
    function onActiveFocusItemChanged() {
      const field = page.Window.window?.activeFocusItem
      let ancestor = field
      while (ancestor && ancestor !== body) ancestor = ancestor.parent
      if (!ancestor) return
      const top = field.mapToItem(body, 0, 0).y
      const bottom = top + field.height + 8
      if (top < page.contentY) page.contentY = Math.max(0, top - 4)
      else if (bottom > page.contentY + page.height) page.contentY = bottom - page.height
    }
  }
}
