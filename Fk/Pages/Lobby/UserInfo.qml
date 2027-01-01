// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic
import QtQuick.Templates as Templates
import Fk
import Fk.Components.Common
import Fk.Components.WaitingRoom
import Fk.Components.Settings as S

Item {
  id: root
  readonly property alias statsModel: stats
  readonly property int minutes: Math.floor((Lua.getPlayerGameData(Cpp.self.id)?.[3] || 0) / 60)
  readonly property bool canEquip: Config.titleServerSupported && !Config.titlePending
      && (Config.ownedTitles.length > 0 || !!Config.myTitle)
  property string editing: ""

  Component.onCompleted: {
    if (Config.titleServerSupported || Config.consoleStartRequested) Config.requestTitleProfile()
  }
  onVisibleChanged: if (!visible) clearPasswords()

  function clearPasswords() {
    oldPassword.clear()
    newPassword.clear()
    confirmPassword.clear()
  }
  function submitPassword() {
    if (!passwordUpdate.enabled) return
    opTimer.start()
    App.setBusy(true)
    Cpp.notifyServer("UpdatePassword", [oldPassword.text, newPassword.text])
    clearPasswords()
  }

  Timer { id: opTimer; interval: 1000 }

  S.Page {
    id: page
    anchors.fill: parent
    visible: !root.editing

    Item {
      id: banner
      Layout.fillWidth: true
      implicitHeight: Math.max(128, Math.min(172, page.height * 0.32, width * 0.215))
      clip: true
      S.Scene {
        anchors.fill: parent
      }
      Rectangle {
        anchors.fill: parent
        visible: banner.width < 550
        color: Qt.alpha(S.Theme.base, 0.65)
      }
      // A paper border masks just the four corners without an offscreen shader.
      Rectangle {
        anchors.fill: parent
        anchors.margins: -10
        color: "transparent"
        radius: S.Theme.radius + 10
        border.width: 10
        border.color: S.Theme.paper
      }

      S.Button {
        objectName: "openMyHome"
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: banner.width < 460 ? 8 : 15
        compact: true
        text: banner.width < 460 ? "" : Lua.tr("My profile")
        hint: Lua.tr("My profile")
        symbol: "profile"
        onClicked: root.editing = "home"
        z: 1
      }
      RowLayout {
        anchors.left: parent.left
        anchors.leftMargin: banner.width < 550 ? 12 : 24
        anchors.verticalCenter: parent.verticalCenter
        width: banner.width < 550 ? banner.width - 24 : Math.max(446, banner.width * 0.70)
        spacing: banner.width < 550 ? 12 : 21
        Basic.AbstractButton {
          id: picture
          Layout.preferredWidth: banner.width < 550 ? 68 : 88
          Layout.preferredHeight: Layout.preferredWidth
          padding: 4
          Accessible.name: Lua.tr("Change avatar")
          hoverEnabled: true
          enabled: !opTimer.running
          onClicked: root.editing = "avatar"
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          background: Rectangle {
            radius: 6
            color: S.Theme.base
            border.width: picture.hovered || picture.visualFocus ? 3 : 1
            border.color: S.Theme.lightGold
          }
          contentItem: Avatar { general: Cpp.self.avatar }
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 5
          Text {
            Layout.fillWidth: true
            Layout.rightMargin: banner.width < 460 ? 36 : banner.width < 550 ? 110 : 0
            color: "#fff8e9"
            font.pixelSize: banner.width < 550 ? 21 : 26
            font.weight: Font.DemiBold
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: Config.hideScreenName ? Lua.tr("Player") : Cpp.self.screenName
          }
          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            S.Icon { visible: banner.width >= 460; name: "clock"; size: 15; color: S.Theme.mist }
            Text {
              text: root.minutes < 100 ? Lua.tr("TotalGameTime: %1 min").arg(root.minutes)
                    : Lua.tr("TotalGameTime: %1 h").arg((root.minutes / 60).toFixed(1))
              color: S.Theme.mist
              font.pixelSize: 13
            }
            Basic.AbstractButton {
              id: switchMode
              objectName: "switchStatsMode"
              enabled: stats.ready
              Layout.leftMargin: banner.width < 460 ? 0 : 6
              Layout.fillWidth: true
              Layout.minimumWidth: 0
              Layout.maximumWidth: Math.min(224, contentItem.implicitWidth + 20)
              implicitHeight: 32
              horizontalPadding: 10
              hoverEnabled: true
              text: stats.sourceText + (stats.ready ? " · " + stats.modeName(stats.selectedMode) : "")
              Accessible.name: Lua.tr("Game Mode") + " · " + text
              Basic.ToolTip.visible: hovered && modeLabel.truncated
              Basic.ToolTip.text: text
              onClicked: root.editing = "stats"
              HoverHandler { cursorShape: switchMode.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
              background: Rectangle {
                radius: 6
                color: switchMode.hovered ? S.Theme.active : Qt.alpha(S.Theme.nav, 0.9)
                border.color: switchMode.visualFocus || switchMode.hovered ? S.Theme.lightGold : Qt.alpha(S.Theme.lightGold, 0.66)
              }
              contentItem: RowLayout {
                spacing: 8
                Text {
                  id: modeLabel
                  Layout.fillWidth: true
                  text: switchMode.text
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  color: S.Theme.lightGold
                  font.pixelSize: 13
                }
                S.Icon { visible: switchMode.enabled; name: "switchMode"; size: 16; color: S.Theme.lightGold }
              }
            }
          }
          RowLayout {
            Layout.topMargin: 2
            spacing: 0
            Repeater {
              model: [
                { label: Lua.tr("Matches"), value: stats.ready ? stats.current.total : "—" },
                { label: Lua.tr("Wins"), value: stats.ready ? stats.current.win : "—" },
                { label: Lua.tr("Win Rate"), value: stats.winRate(stats.current) }
              ]
              Row {
                required property var modelData
                required property int index
                spacing: banner.width < 550 ? 5 : 9
                rightPadding: spacing
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: parent.index > 0
                  width: 1
                  height: 13
                  color: Qt.alpha(S.Theme.mist, 0.35)
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  color: S.Theme.mist
                  text: parent.modelData.label
                  font.pixelSize: 13
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  color: S.Theme.lightGold
                  text: parent.modelData.value
                  font.pixelSize: 17
                  font.weight: Font.DemiBold
                }
              }
            }
          }
        }
      }
    }

    GeneralHighlights {
      stats: root.statsModel
      visible: root.statsModel.mostPlayed.length > 0
    }

    S.Panel {
      component ProfileRow: RowLayout {
        required property string symbol
        required property string label
        Layout.fillWidth: true
        Layout.minimumHeight: Math.max(55, Math.min(72, page.height * 0.13))
        spacing: 10
        S.Icon { name: parent.symbol; size: 19 }
        Text {
          Layout.preferredWidth: 90
          text: parent.label
          font.pixelSize: 15
          font.weight: Font.DemiBold
          color: S.Theme.ink
          elide: Text.ElideRight
        }
      }
      ProfileRow {
        symbol: "profile"
        label: Lua.tr("Avatar")
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 1
          Text {
            Layout.fillWidth: true
            text: Lua.tr(Cpp.self.avatar)
            color: S.Theme.ink
            textFormat: Text.PlainText
            font.pixelSize: 15
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: Cpp.self.avatar
            visible: text !== Lua.tr(Cpp.self.avatar)
            textFormat: Text.PlainText
            font.pixelSize: 12
            color: S.Theme.muted
            elide: Text.ElideRight
          }
        }
        S.Button {
          id: changeAvatar
          objectName: "changeAvatar"
          Layout.preferredWidth: Math.max(110, implicitWidth, changeTitle.implicitWidth)
          text: Lua.tr("Change avatar")
          primary: true
          enabled: !opTimer.running
          onClicked: root.editing = "avatar"
        }
      }
      S.Divider {}
      ProfileRow {
        symbol: "badge"
        label: Lua.tr("Title")
        TitleItem {
          visible: !!Config.myTitle && !Config.hideAllTitles
          title: "【" + Config.myTitle + "】"
          style: Config.myTitleStyle
        }
        Text {
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          color: S.Theme.muted
          font.pixelSize: 14
          text: {
            if (!Config.titleServerSupported) return Lua.tr("Titles unavailable on this server")
            if (Config.myTitle) return Config.hideAllTitles ? Lua.tr("Titles hidden") : ""
            return Config.ownedTitles.length ? Lua.tr("(None)") : Lua.tr("No titles yet")
          }
        }
        S.Button {
          id: changeTitle
          objectName: "changeTitle"
          Layout.preferredWidth: changeAvatar.Layout.preferredWidth
          text: Config.titlePending ? Lua.tr("Updating…") : Lua.tr("Change title")
          enabled: root.canEquip
          Rectangle {
            objectName: "titleMenuNewDot"
            visible: Config.hasNewTitles
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: -3
            width: 10; height: 10; radius: 5
            color: "#e5484d"
            border.color: "white"
          }
          onClicked: root.editing = "title"
        }
      }
      S.Button {
        visible: Config.titleTestEdition
        text: Lua.tr("Preview title styles")
        onClicked: {
          if (titlePreview.item) (titlePreview.item as Templates.Popup).open()
          else titlePreview.active = true
        }
      }
      Loader {
        id: titlePreview
        active: false
        source: Config.titleTestEdition ? Cpp.path + "/packages/player_titles_test/qml/TitlePreview.qml" : ""
        onLoaded: (item as Templates.Popup).open()
      }
    }

    S.Panel {
      title: Lua.tr("Account security")
      symbol: "lock"
      gap: 7

      GridLayout {
        Layout.fillWidth: true
        columns: width < 565 || passwordUpdate.implicitWidth > 150 ? 2 : 4
        columnSpacing: 10
        rowSpacing: 10
        component PasswordField: S.Field {
          echoMode: TextInput.Password
          passwordMaskDelay: 0
          inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
          Layout.preferredWidth: 130
        }
        PasswordField {
          id: oldPassword
          objectName: "oldPassword"
          placeholderText: Lua.tr("Old Password")
          onAccepted: newPassword.forceActiveFocus()
        }
        PasswordField {
          id: newPassword
          objectName: "newPassword"
          placeholderText: Lua.tr("New Password")
          onAccepted: confirmPassword.forceActiveFocus()
        }
        PasswordField {
          id: confirmPassword
          objectName: "confirmPassword"
          placeholderText: Lua.tr("Confirm password")
          invalid: length > 0 && text !== newPassword.text
          onAccepted: root.submitPassword()
        }
        S.Button {
          id: passwordUpdate
          objectName: "updatePassword"
          Layout.preferredWidth: Math.max(changeAvatar.Layout.preferredWidth, implicitWidth)
          Layout.alignment: Qt.AlignRight
          text: Lua.tr("Update Password")
          primary: true
          enabled: oldPassword.length > 0 && newPassword.length > 0 && !opTimer.running
              && newPassword.text === confirmPassword.text
          onClicked: root.submitPassword()
        }
      }
      Text {
        visible: confirmPassword.invalid
        text: Lua.tr("Passwords do not match")
        font.pixelSize: 13
        color: S.Theme.danger
      }
    }
  }

  ModeStatistics {
    id: stats
    objectName: "modeStatistics"
    anchors.fill: parent
    visible: root.editing === "stats" || root.editing === "homeModes"
    onFinished: root.editing = root.editing === "homeModes" ? "home" : ""
  }

  Loader {
    active: root.editing === "home" || root.editing === "homeModes"
    visible: root.editing === "home"
    anchors.fill: parent
    sourceComponent: PlayerHome {
      stats: root.statsModel
      onFinish: root.editing = ""
      onSwitchMode: root.editing = "homeModes"
    }
  }

  Loader {
    anchors.fill: parent
    active: root.editing === "avatar" || root.editing === "title"
    sourceComponent: ProfilePicker {
      avatars: root.editing === "avatar"
      onCancelled: {
        if (!avatars) Config.markTitlesSeen()
        root.editing = ""
      }
      onConfirmed: id => {
        if (avatars) {
          if (opTimer.running) return
          opTimer.start()
          App.setBusy(true)
          Cpp.notifyServer("UpdateAvatar", id)
        } else {
          Config.equipTitle(id)
          Config.markTitlesSeen()
        }
        root.editing = ""
      }
    }
  }
}
