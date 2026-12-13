// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick
import Fk

QtObject {
  readonly property var styles: [
    {
      key: "jade", name: "Moonlit lake", scene: "panorama.svg", symbol: "moon", radius: 10,
      paper: "#f5f4ee", panel: "#fffefa", ink: "#1d3841", muted: "#586e73", rule: "#dfe2d9",
      accent: "#176763", wash: "#e8f2ed", gold: "#b28a46", highlight: "#f5d69c",
      nav: "#193e49", base: "#102e3b", active: "#36575a", secondary: "#946519", dark: false
    },
    {
      key: "blossom", name: "Peach blossom", scene: "blossom.svg", symbol: "flower", radius: 16,
      paper: "#fff4ef", panel: "#fffdfb", ink: "#502d3e", muted: "#865c6a", rule: "#eed8d9",
      accent: "#ac4061", wash: "#fbe4e9", gold: "#bd764b", highlight: "#ffd9b5",
      nav: "#753750", base: "#431f38", active: "#934f64", secondary: "#9b5130", dark: false
    },
    {
      key: "gold", name: "Gilded dusk", scene: "dusk.svg", symbol: "lantern", radius: 4,
      paper: "#17191e", panel: "#24262c", ink: "#fff3da", muted: "#c5bca9", rule: "#51483c",
      accent: "#ecc277", wash: "#3d352c", gold: "#d3a454", highlight: "#ffda8d",
      nav: "#292428", base: "#100f15", active: "#52402f", secondary: "#efab7d", dark: true
    },
    {
      key: "orbit", name: "Starfall", scene: "starfall.svg", symbol: "orbit", radius: 12,
      paper: "#101528", panel: "#1b2240", ink: "#f0f3ff", muted: "#b1bfdf", rule: "#394465",
      accent: "#89dffd", wash: "#283858", gold: "#bdadff", highlight: "#9ee7ff",
      nav: "#253662", base: "#10142b", active: "#3c4c80", secondary: "#cdb8ff", dark: true
    }
  ]
  readonly property var current: styles.find(s => s.key === Config.playerStyle) || styles[0]
  readonly property bool animated: Config.playerMotion > 0
  readonly property bool ambient: Config.playerMotion === 2
  readonly property bool dark: current.dark
  readonly property int radius: current.radius
  readonly property int smallRadius: Math.round(radius * 0.6)
  readonly property color paper: current.paper
  readonly property color panel: current.panel
  readonly property color ink: current.ink
  readonly property color muted: current.muted
  readonly property color rule: current.rule
  readonly property color jade: current.accent
  readonly property color wash: current.wash
  readonly property color gold: current.gold
  readonly property color lightGold: current.highlight
  readonly property color secondary: current.secondary
  readonly property color danger: dark ? "#ffaaa4" : "#b04135"
  readonly property color nav: current.nav
  readonly property color base: current.base
  readonly property color active: current.active
  readonly property color onAccent: dark ? base : "#ffffff"
  readonly property color mist: Qt.tint("#ffffff", Qt.alpha(nav, 0.18))
  readonly property color input: Qt.tint(panel, Qt.alpha(ink, 0.04))
  readonly property color pressed: Qt.tint(panel, Qt.alpha(jade, 0.18))
  readonly property color disabled: Qt.tint(panel, Qt.alpha(muted, 0.13))
  readonly property color outline: Qt.tint(rule, Qt.alpha(muted, 0.24))
  readonly property url panorama: Qt.resolvedUrl(current.scene)
  readonly property url foothills: Qt.resolvedUrl("foothills.svg")

  function select(key, level) {
    if (key === Config.playerStyle && level === Config.playerMotion) return
    Config.playerStyle = key
    Config.playerMotion = level
    Config.saveConf()
  }
}
