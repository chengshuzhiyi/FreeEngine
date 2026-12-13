// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Controls.Basic as Basic
import Fk
import Fk.Components.Settings as S

Item {
  id: root
  property bool onlyMissing: true
  property var allItems: []
  property int readyCount: 0
  readonly property int missingCount: allItems.length - readyCount
  readonly property string query: search.text.trim().toLowerCase()
  readonly property int margin: width < 550 ? 12 : 26

  function refresh() {
    const y = packList.contentY
    const list = Config.serverPackSyncSupported ? PackSync.allServerPacksWithStatus() : []
    readyCount = list.filter(it => it.status === "ready").length
    allItems = list
    // Rebuilding delegates resets contentY. Wait for the new heights before restoring it.
    if (y > 0) {
      Qt.callLater(() => {
        packList.forceLayout()
        packList.contentY = Math.max(0, Math.min(y, packList.contentHeight - packList.height))
      })
    }
  }

  Connections {
    target: PackSync
    function onRevisionChanged() { root.refresh() }
  }
  Component.onCompleted: refresh()

  ColumnLayout {
    anchors.fill: parent
    anchors.leftMargin: root.margin
    anchors.rightMargin: root.margin
    anchors.topMargin: 2
    anchors.bottomMargin: 14
    spacing: 12

    S.Panel {
      gap: 10
      RowLayout {
        Layout.fillWidth: true
        spacing: 9
        S.Icon { name: "box"; size: 20 }
        Text {
          Layout.fillWidth: true
          font.pixelSize: 15
          font.weight: Font.DemiBold
          color: S.Theme.ink
          wrapMode: Text.Wrap
          text: {
            if (!Config.serverPackSyncSupported) return PackSync.tr("PackSyncUnsupported")
            if (!root.allItems.length) return PackSync.tr("PackSyncNotConnected")
            if (!root.missingCount) return PackSync.tr("PackSyncAllReady")
            return PackSync.tr("PackSyncSummary").arg(root.allItems.length)
                .arg(root.readyCount).arg(root.missingCount)
          }
        }
        S.Button {
          symbol: "reset"
          text: PackSync.tr("PackSyncRefresh")
          compact: true
          flat: true
          onClicked: PackSync.bumpRevision()
        }
      }
      Rectangle {
        Layout.fillWidth: true
        visible: root.allItems.length > 0
        implicitHeight: 5
        radius: 3
        color: S.Theme.outline
        Rectangle {
          height: parent.height
          radius: parent.radius
          color: S.Theme.jade
          width: parent.width * root.readyCount / Math.max(1, root.allItems.length)
        }
      }
      Flow {
        id: actions
        readonly property bool canDownload: root.allItems.some(it => it.diskStatus !== "ready")
        readonly property bool canApply: !PackSync.downloading && PackSync.pendingReconnect
            && (PackSync.coreChanged || !PackSync.inStartedGame)
        readonly property bool hasProgress: PackSync.downloading && !!PackSync.activeProgressText
        Layout.fillWidth: true
        visible: canDownload || canApply || hasProgress
        spacing: 8
        S.Button {
          objectName: "downloadMissing"
          visible: actions.canDownload
          enabled: !PackSync.downloading
          compact: true
          primary: true
          text: PackSync.tr("PackSyncDownloadAll")
          onClicked: PackSync.enqueueDownload(PackSync.missingServerPacks())
        }
        S.Button {
          visible: actions.canApply
          compact: true
          primary: true
          text: PackSync.tr(PackSync.coreChanged ? "PackSyncQuitGame" : "PackSyncReturnLobby")
          onClicked: PackSync.applyDownloadedPacks()
        }
        Text {
          visible: actions.hasProgress
          text: PackSync.activeProgressText
          textFormat: Text.PlainText
          font.pixelSize: 13
          color: S.Theme.jade
          height: 32
          verticalAlignment: Text.AlignVCenter
          width: Math.min(implicitWidth, parent.width)
          elide: Text.ElideRight
        }
      }
    }

    GridLayout {
      Layout.fillWidth: true
      visible: root.allItems.length > 0
      columns: width < filters.implicitWidth + 230 ? 1 : 2
      columnSpacing: 12
      rowSpacing: 8
      RowLayout {
        id: filters
        spacing: 6
        S.Button {
          objectName: "missingFilter"
          compact: true
          primary: root.onlyMissing
          text: PackSync.tr("PackSyncMissingOnly") + " (" + root.missingCount + ")"
          onClicked: root.onlyMissing = true
        }
        S.Button {
          objectName: "allFilter"
          compact: true
          primary: !root.onlyMissing
          text: PackSync.tr("PackSyncShowAll") + " (" + root.allItems.length + ")"
          onClicked: root.onlyMissing = false
        }
      }
      S.Field {
        id: search
        objectName: "packSearch"
        searchable: true
        placeholderText: PackSync.tr("PackSyncSearchPlaceholder")
        font.pixelSize: 13
      }
    }

    ListView {
      id: packList
      objectName: "serverPacks"
      Layout.fillWidth: true
      Layout.fillHeight: true
      boundsBehavior: Flickable.StopAtBounds
      clip: true
      spacing: 8
      Basic.ScrollBar.vertical: Basic.ScrollBar { width: 8 }
      model: root.allItems.filter(it => (!root.onlyMissing || it.status !== "ready")
          && (!root.query || it.searchBlob.includes(root.query)))

      delegate: Rectangle {
        id: card
        required property var modelData
        readonly property string stateName: modelData.status
        readonly property bool busy: stateName === "queued" || stateName === "downloading"
        readonly property bool canRemove: modelData.diskStatus !== "missing" && modelData.name !== "freekill-core"
            && !modelData.required
        readonly property bool canDownload: stateName !== "ready" && stateName !== "downloaded"
        readonly property color stateColor: stateName === "ready" ? S.Theme.jade
            : S.Theme.dark ? Qt.lighter(PackSync.statusColor(stateName), 1.46) : Qt.darker(PackSync.statusColor(stateName), 1.22)
        width: packList.width - (packList.contentHeight > packList.height ? 10 : 0)
        implicitHeight: cardLayout.implicitHeight + 24
        radius: S.Theme.radius
        color: S.Theme.panel
        border.color: S.Theme.rule

        GridLayout {
          id: cardLayout
          x: 16
          y: 12
          width: parent.width - 32
          columns: width < 460 ? 1 : 2
          columnSpacing: 12
          rowSpacing: 8
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            RowLayout {
              Layout.fillWidth: true
              spacing: 8
              Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: card.modelData.title
                textFormat: Text.PlainText
                color: S.Theme.ink
                font.pixelSize: 15
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
              }
              Text {
                visible: card.modelData.required
                color: S.Theme.secondary
                text: PackSync.tr("PackSyncRequiredTag")
                font.pixelSize: 12
              }
              Rectangle {
                implicitWidth: statusLabel.implicitWidth + 16
                implicitHeight: 24
                radius: 5
                color: Qt.alpha(card.stateColor, 0.1)
                Text {
                  id: statusLabel
                  anchors.centerIn: parent
                  color: card.stateColor
                  text: PackSync.statusLabel(card.stateName)
                  font.pixelSize: 12
                }
              }
            }
            Text {
              Layout.fillWidth: true
              visible: !!text
              text: [card.modelData.title !== card.modelData.name ? card.modelData.name : "",
                     card.modelData.summary].filter(Boolean).join("  ·  ")
              textFormat: Text.PlainText
              color: S.Theme.muted
              font.pixelSize: 13
              wrapMode: Text.Wrap
            }
          }
          RowLayout {
            spacing: 6
            visible: card.canDownload || card.canRemove
            S.Button {
              compact: true
              primary: true
              visible: card.canDownload
              enabled: !card.busy
              text: {
                switch (card.stateName) {
                  case "disabled": return PackSync.tr("PackSyncEnable")
                  case "outdated": return PackSync.tr("PackSyncUpdate")
                  case "error": return PackSync.tr("PackSyncRetryFailed")
                  default: return card.busy ? PackSync.statusLabel(card.stateName) : PackSync.tr("PackSyncDownload")
                }
              }
              onClicked: PackSync.enqueueDownload([card.modelData.entry])
            }
            S.Button {
              objectName: "remove_" + card.modelData.name
              compact: true
              visible: card.canRemove
              enabled: !PackSync.downloading && !card.busy
              accent: S.Theme.danger
              text: PackSync.tr("PackSyncRemove")
              onClicked: {
                removeDialog.packName = card.modelData.name
                removeDialog.open()
              }
            }
          }
        }
      }

      ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 24
        visible: root.allItems.length > 0 && !packList.count
        spacing: 12
        S.Icon {
          Layout.alignment: Qt.AlignHCenter
          name: root.onlyMissing && !root.missingCount ? "check" : "search"
          size: 36
        }
        Text {
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: PackSync.tr(root.onlyMissing && !root.missingCount ? "PackSyncAllReady" : "PackSyncNoMatch")
          font.pixelSize: 15
          color: S.Theme.muted
        }
      }
    }
  }

  MessageDialog {
    id: removeDialog
    property string packName: ""
    title: PackSync.tr("PackSyncRemove")
    informativeText: PackSync.tr("PackSyncRemoveConfirm").arg(packName)
    buttons: MessageDialog.Ok | MessageDialog.Cancel
    onAccepted: {
      const current = root.allItems.find(it => it.name === packName)
      if (!current || current.required || packName === "freekill-core" || PackSync.downloading) return
      Pacman.removePack(packName)
      Mediator.notify(null, "RefreshPackageList", "")
      PackSync.bumpRevision()
    }
  }
}
