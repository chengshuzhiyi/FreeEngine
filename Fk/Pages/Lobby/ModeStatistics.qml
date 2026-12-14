// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import Fk
import Fk.Components.Settings as S

ColumnLayout {
  id: root
  signal finished()
  signal showcaseSaved()
  signal signatureSaved()
  property int playerId: Cpp.self.id
  readonly property bool own: playerId === Cpp.self.id
  readonly property bool homesSupported: !Config.consoleStartRequested
      && Config.serverFeatures.includes("ProfileStats") && Config.serverFeatures.includes("PlayerHomes")
  property string playerName: own ? Cpp.self.screenName : ""
  property string avatar: own ? Cpp.self.avatar : ""
  property string general: ""
  property string signature: ""
  property string signatureError: ""
  readonly property int signatureLimit: 60
  readonly property bool signatureSupported: homesSupported && Config.serverFeatures.includes("ProfileSignatures")
  readonly property bool canEditSignature: own && ready && (!signatureSupported || source === "server")
  readonly property bool savingSignature: signatureTimeout.running
  property var leaders: []
  // Query this account's local match history once. Other players see server data only.
  readonly property var deviceRows: own && ready ? loadLocalLeaders() : []
  readonly property var localRows: deviceRows.filter(r => r.mode === selectedMode && !isExcludedMode(r.mode))
  readonly property var serverRows: leaders.filter(r => r.mode === selectedMode && r.general && r.total > 0
      && !isExcludedMode(r.mode))
  // 服务器支持个人战绩时，排行榜只使用服务器记录；
  // 本机历史仅在服务器不支持战绩或玩家主动切换时使用，避免混合两个数据源。
  property bool preferLocalLeaders: false
  readonly property bool canSwitchLeaders: localRows.length > 0 && serverRows.length > 0
  readonly property bool localLeaders: localRows.length > 0 && (source === "local" || preferLocalLeaders)
  readonly property var modeRows: localLeaders ? localRows : serverRows
  property bool saveFailed: false
  readonly property bool saving: saveTimeout.running
  readonly property bool canEdit: own && (!homesSupported || source === "server")
  readonly property var mostPlayed: ranked(false)
  readonly property var highestRate: ranked(true)

  function ranked(byRate) {
    const rows = modeRows.filter(r => !byRate || r.win > 0)
    return rows.sort((a,b) => {
      const rate = b.win * a.total - a.win * b.total
      const count = b.total - a.total
      return (byRate ? rate || count : count || rate) || (a.general < b.general ? -1 : 1)
    }).slice(0, 3)
  }

  function localKey() {
    return Cpp.peerAddress() + "/" + playerId
  }

  function signatureLength(text) {
    // Qt's JS engine can count each half of a UTF-16 surrogate pair separately.
    return text.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length
  }

  function saveSignature(text) {
    if (!canEditSignature || savingSignature) return
    const value = text.trim()
    if (signatureLength(value) > signatureLimit) return
    signatureError = ""
    if (signatureSupported) {
      signatureTimeout.start()
      Cpp.notifyServer("UpdateSignature", [value])
    } else {
      const prefs = Config.conf.profileSignatures || {}
      if (value) prefs[localKey()] = value
      else delete prefs[localKey()]
      Config.conf.profileSignatures = prefs
      Config.saveConf()
      signature = value
      signatureSaved()
    }
  }

  Timer {
    id: signatureTimeout
    interval: 4500
    onTriggered: root.signatureError = Lua.tr("Could not save signature. Please retry.")
  }

  function saveShowcase(g) {
    if (!canEdit || saving) return
    saveFailed = false
    if (homesSupported) {
      saveTimeout.start()
      Cpp.notifyServer("UpdateShowcase", [g])
    } else {
      const prefs = Config.conf.profileShowcase || {}
      prefs[localKey()] = g
      Config.conf.profileShowcase = prefs
      Config.saveConf()
      general = g
      showcaseSaved()
    }
  }

  Timer {
    id: saveTimeout
    interval: 4500
    onTriggered: root.saveFailed = true
  }
  spacing: 10
  readonly property int margin: width < 550 ? 12 : 26
  property string source: "pending"
  property string selectedMode: ""
  property var records: []
  readonly property var current: records.find(row => row.mode === selectedMode)
      ?? { mode: selectedMode, total: 0, win: 0 }
  readonly property bool ready: source === "local" || source === "server"
  readonly property string sourceText: {
    if (source === "pending") return Lua.tr("Loading stats…")
    if (source === "server") return Lua.tr("Server stats")
    if (source === "local") return Lua.tr("Local stats")
    return Lua.tr("Stats unavailable")
  }

  function modeName(mode) {
    return mode ? PackSync.resolveGameModeName(mode) : Lua.tr("All modes")
  }

  // Internal modes that must not be counted in profile statistics.
  function isExcludedMode(mode) {
    const value = typeof mode === "string" ? mode : ""
    return value.startsWith("glory_days_rank") || value === "hufu_save"
        || value === "hx_1v2__jindou" || value === "hx_1v2_jindou"
  }

  function winRate(row) {
    return row && row.total ? (100 * row.win / row.total).toFixed(1) + "%" : "—"
  }

  // The headline totals never mix local matches with server records.
  function setRecords(rows, origin) {
    const all = { mode: "", total: 0, win: 0 }
    const result = [all]
    for (const row of rows) {
      const total = Number(row.total)
      const win = Number(row.win)
      if (!row.mode || isExcludedMode(row.mode) || !Number.isSafeInteger(total) || !Number.isSafeInteger(win)
          || total < 0 || win < 0 || win > total) continue
      result.push({ mode: row.mode, total, win })
      all.total += total
      all.win += win
    }
    records = result
    source = origin
  }

  function localFilter() {
    const address = Cpp.peerAddress()
    if (!own || !Number.isSafeInteger(playerId) || !address) return ""
    return " WHERE pid=" + playerId + " AND server_addr='" + address.replace(/'/g, "''")
           + "' AND result IN (1,2,3)"
           + " AND mode NOT LIKE 'glory_days_rank%'"
           + " AND mode NOT IN ('hufu_save','hx_1v2__jindou','hx_1v2_jindou')"
  }

  function loadLocalLeaders() {
    const filter = localFilter()
    if (!filter) return []
    const rows = Cpp.sqlquery(
      "WITH games AS (SELECT mode, general, deputy_general, result FROM myGameData" + filter +
      "), picks AS (SELECT mode,general,result FROM games UNION ALL " +
      "SELECT mode,deputy_general,result FROM games WHERE deputy_general<>'' AND deputy_general IS NOT general), " +
      "stats AS (SELECT mode,general,COUNT(*) AS total,SUM(result=1) AS win FROM picks " +
      "WHERE general<>'' GROUP BY mode,general) SELECT * FROM stats UNION ALL " +
      "SELECT '',general,SUM(total),SUM(win) FROM stats GROUP BY general;")
    return Array.from(rows || [], r => ({mode:r.mode, general:r.general, total:Number(r.total), win:Number(r.win)}))
  }

  function readLocal() {
    // A public profile must never fall back to the viewer's saved games.
    source = "unavailable"
    if (!own) return
    const filter = localFilter()
    if (!filter) return
    const rows = Cpp.sqlquery(
      "SELECT mode, COUNT(*) AS total, SUM(result=1) AS win FROM myGameData" + filter + " GROUP BY mode;")
    if (rows != null) {
      setRecords(Array.from(rows), "local")
    }
  }

  Component.onCompleted: {
    if (own && !signatureSupported)
      signature = Config.conf.profileSignatures?.[localKey()] || ""
    if (own && !homesSupported) {
      general = Config.conf.profileShowcase?.[localKey()] || ""
    }
    if (!Config.consoleStartRequested && Config.serverFeatures.includes("ProfileStats") && (own || homesSupported)) {
      timeout.start()
      if (own) Cpp.notifyServer("GetProfileStats", "")
      else Cpp.notifyServer("GetPlayerHome", [playerId])
    } else {
      readLocal()
    }
  }

  Timer {
    id: timeout
    interval: 4500
    onTriggered: root.readLocal()
  }

  Connections {
    target: Mediator
    function onCommandGot(sender, command, data) {
      if (command !== "ProfileStats" && command !== "ShowcaseUpdated" && command !== "SignatureUpdated") return
      if (Number(data?.playerId) !== root.playerId) return
      if (command === "SignatureUpdated") {
        if (!root.own || !signatureTimeout.running) return
        signatureTimeout.stop()
        if (data.ok && typeof data.signature === "string") {
          root.signature = data.signature
          root.signatureSaved()
        } else {
          root.signatureError = Lua.tr(data.error === "blocked" ? "Please reword your signature."
              : data.error === "muted" ? "You can only clear your signature while muted."
              : "Could not save signature. Please retry.")
        }
        return
      }
      if (command === "ShowcaseUpdated") {
        if (!root.own || !saveTimeout.running) return
        saveTimeout.stop()
        root.saveFailed = !data.ok
        if (data.ok) {
          root.general = data.general || ""
          root.showcaseSaved()
        }
        return
      }
      if (!timeout.running) return
      timeout.stop()
      if (!data.ok) {
        root.readLocal()
        return
      }
      if (!root.own) {
        root.playerName = data.name || ""
        root.avatar = data.avatar || ""
      }
      root.leaders = Array.from(data.leaders || []).filter(r => !root.isExcludedMode(r.mode))
      if (root.homesSupported) root.general = data.general || ""
      if (root.signatureSupported) root.signature = data.signature || ""
      root.setRecords(Array.from(data.modes || []), "server")
    }
  }

  function options() {
    // Keep historical modes even if their packages are no longer installed.
    const rows = records.slice(1)
    const known = new Set(rows.map(row => row.mode))
    function add(mode) {
      if (!mode || known.has(mode) || isExcludedMode(mode)) return
      known.add(mode)
      rows.push({ mode, total: 0, win: 0 })
    }
    for (const mode of Array.from(Lua.getGameModes() || [])) {
      if (PackSync.isModeAllowedOnServer(mode.orig_name)) add(mode.orig_name)
    }
    for (const pack of Config.serverPackCatalog) {
      if (Config.serverHiddenPacks.includes(pack.name)) continue
      for (const mode of Array.from(pack.modes || [])) add(mode.name)
    }
    rows.sort((a, b) => b.total - a.total || modeName(a.mode).localeCompare(modeName(b.mode)))
    return [records[0], ...rows]
  }

  RowLayout {
    Layout.fillWidth: true
    Layout.leftMargin: root.margin
    Layout.rightMargin: root.margin
    spacing: 14
    S.Button {
      objectName: "statsBack"
      symbol: "back"
      text: Lua.tr("Back")
      onClicked: root.finished()
    }
    Text {
      Layout.fillWidth: true
      text: root.sourceText
      font.pixelSize: 16
      font.weight: Font.DemiBold
      color: S.Theme.ink
    }
  }
  Text {
    Layout.leftMargin: root.margin
    Layout.rightMargin: root.margin
    Layout.fillWidth: true
    text: Lua.tr(root.source === "server" ? "Only matches counted by this server are included."
                                         : "Only matches saved on this device for this account and server are included.")
    font.pixelSize: 13
    color: S.Theme.muted
    wrapMode: Text.Wrap
  }

  component Cell: Text {
    Layout.preferredWidth: root.width < 550 ? 66 : 90
    color: S.Theme.ink
    font.pixelSize: 14
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignRight
    elide: Text.ElideRight
  }
  component StatsLine: RowLayout {
    property var record: null
    property bool selected: false
    spacing: 8
    S.Icon { name: "check"; opacity: parent.selected ? 1 : 0 }
    Cell {
      Layout.fillWidth: true
      horizontalAlignment: Text.AlignLeft
      text: parent.record ? root.modeName(parent.record.mode) : Lua.tr("Game Mode")
      font.weight: parent.selected ? Font.DemiBold : Font.Normal
      wrapMode: Text.Wrap
      elide: Text.ElideNone
    }
    Cell { text: parent.record ? parent.record.total : Lua.tr("Matches") }
    Cell { text: parent.record ? parent.record.win : Lua.tr("Wins") }
    Cell { text: parent.record ? root.winRate(parent.record) : Lua.tr("Win Rate"); color: S.Theme.jade }
  }

  StatsLine {
    Layout.fillWidth: true
    Layout.leftMargin: root.margin + 14
    Layout.rightMargin: root.margin + 14
  }
  ListView {
    id: modes
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.leftMargin: root.margin
    Layout.rightMargin: root.margin
    Layout.bottomMargin: 14
    clip: true
    spacing: 6
    boundsBehavior: Flickable.StopAtBounds
    Basic.ScrollBar.vertical: Basic.ScrollBar { width: 8 }
    model: root.visible && root.ready ? root.options() : []
    delegate: Basic.AbstractButton {
      id: option
      required property var modelData
      readonly property bool chosen: root.selectedMode === modelData.mode
      objectName: "statsMode_" + modelData.mode
      width: modes.width
      implicitHeight: Math.max(46, contentItem.implicitHeight + 20)
      horizontalPadding: 14
      hoverEnabled: true
      Accessible.name: root.modeName(modelData.mode)
      Accessible.selected: chosen
      HoverHandler { cursorShape: Qt.PointingHandCursor }
      background: Rectangle {
        radius: S.Theme.smallRadius
        color: option.chosen || option.hovered ? S.Theme.wash : S.Theme.panel
        border.color: option.visualFocus ? S.Theme.gold : option.chosen ? S.Theme.jade : S.Theme.rule
      }
      contentItem: StatsLine { record: option.modelData; selected: option.chosen }
      onClicked: {
        root.selectedMode = modelData.mode
        root.finished()
      }
    }
  }
}
