// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

Item {
  id: root
  property var design: Theme.current
  property bool animate: true
  property bool showArt: true
  property real artOpacity: 1
  property real spread: 0.39
  readonly property bool moving: Theme.ambient && visible && animate && width > 0 && height > 0
      && Window.window?.active === true
  property real phase: 0
  clip: true

  Image {
    anchors.fill: parent
    source: root.showArt ? Qt.resolvedUrl(root.design.scene) : ""
    // Keep an SVG sharp at lobby size without rasterizing at every intermediate resize.
    sourceSize.height: height <= 320 ? 320 : height <= 768 ? 768 : 1080
    fillMode: Image.PreserveAspectCrop
    horizontalAlignment: Image.AlignRight
    opacity: root.artOpacity
  }

  // A single cycle drives every ornament. No animation runs on hidden pages.
  NumberAnimation on phase {
    from: 0; to: 1
    duration: 24000
    loops: Animation.Infinite
    running: root.moving
  }
  Repeater {
    model: root.moving ? (root.design.key === "orbit" ? 4 : 10) : 0
    delegate: Item {
      id: mote
      required property int index
      readonly property bool petal: root.design.key === "blossom"
      readonly property bool lantern: root.design.key === "gold"
      readonly property bool comet: root.design.key === "orbit"
      readonly property real t: (root.phase * (2 + index % 3) + index * 0.38197) % 1
      readonly property real u: comet ? Math.min(1, t * 4) : t
      readonly property real size: (petal ? 7 : lantern ? 5 : 2) + index % 3
      readonly property real lane: ((index * 0.618 + 0.09) % 1) * root.spread
      x: root.width * (1 - lane) + (comet ? -u * 105 : Math.sin(t * 7 + index) * (petal ? 21 : 8))
      y: root.height * (comet ? 0.07 + index * 0.13 : petal ? t : 1 - t) + (comet ? u * 58 : 0)
      opacity: Math.sin(u * Math.PI) * (petal ? 0.96 : 0.82)
      rotation: comet ? -29 : petal ? 330 * t + index * 47 : lantern ? Math.sin(t * 8) * 10 : 0

      Rectangle {
        anchors.centerIn: parent
        width: mote.size * 3.8
        height: width
        radius: width / 2
        visible: !mote.petal
        color: Qt.alpha(root.design.highlight, 0.14)
      }
      Rectangle {
        visible: mote.comet
        width: 66; height: 1.5
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0; color: "#deffff" }
          GradientStop { position: 1; color: "transparent" }
        }
      }
      Rectangle {
        anchors.centerIn: parent
        width: mote.size
        height: mote.size * (mote.petal ? 0.53 : mote.lantern ? 1.45 : 1)
        radius: mote.lantern ? 1 : width / 2
        color: mote.petal ? "#ffe2de" : root.design.highlight
        border.width: mote.lantern ? 1 : 0
        border.color: "#ee9546"
      }
    }
  }
}
