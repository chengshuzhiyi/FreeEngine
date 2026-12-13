// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

// A short entrance on the container leaves its layout and scroll position intact.
ParallelAnimation {
  id: reveal
  required property Item view
  function play() {
    if (Theme.animated && view.visible) restart()
  }
  NumberAnimation {
    target: reveal.view
    property: "opacity"
    from: 0.53; to: 1
    duration: 145
    easing.type: Easing.OutCubic
  }
  NumberAnimation {
    target: reveal.view
    property: "scale"
    from: 0.985; to: 1
    duration: 185
    easing.type: Easing.OutCubic
  }
}
