// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import Fk
import Fk.Components.Settings as S

ColumnLayout {
  id: root
  required property ModeStatistics stats
  property bool editing: false
  readonly property bool busy: stats.savingSignature
  readonly property bool editable: stats.canEditSignature
  Layout.fillWidth: true
  Layout.minimumWidth: 0
  visible: editable || !!stats.signature
  spacing: 7

  Connections {
    target: root.stats
    function onSignatureSaved() { root.editing = false }
  }

  Basic.AbstractButton {
    id: line
    objectName: "profileSignature"
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    visible: !root.editing
    enabled: root.editable
    hoverEnabled: enabled
    implicitHeight: Math.max(26, implicitContentHeight + 6)
    horizontalPadding: 7
    verticalPadding: 3
    text: root.stats.signature || Lua.tr("Add a profile signature")
    Accessible.role: root.editable ? Accessible.Button : Accessible.StaticText
    Accessible.name: root.editable ? Lua.tr("Edit signature") : text
    Accessible.description: text
    HoverHandler { enabled: line.enabled; cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
      radius: S.Theme.smallRadius
      color: line.hovered || line.visualFocus ? Qt.tint(S.Theme.base, Qt.alpha("white", 0.10))
                                                : Qt.alpha(S.Theme.base, 0.54)
      border.color: line.visualFocus ? S.Theme.lightGold : "transparent"
    }
    contentItem: RowLayout {
      spacing: 8
      S.Icon { name: "message"; color: S.Theme.lightGold; size: 17; Layout.alignment: Qt.AlignTop }
      Text {
        objectName: "signatureText"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        text: line.text
        textFormat: Text.PlainText
        font.pixelSize: 14
        wrapMode: Text.Wrap
        color: root.stats.signature ? "#fff9e9" : S.Theme.mist
      }
      S.Icon { visible: root.editable; name: "pen"; color: S.Theme.lightGold; size: 17 }
    }
    onClicked: {
      root.stats.signatureError = ""
      field.text = root.stats.signature
      root.editing = true
      field.forceActiveFocus()
    }
  }

  S.Field {
    id: field
    objectName: "signatureInput"
    readonly property string draft: text.replace(/[\x00-\x1f\x7f-\x9f\u2028\u2029]/g, " ").trim()
    readonly property int count: root.stats.signatureLength(draft)
    visible: root.editing
    enabled: !root.busy
    invalid: count > root.stats.signatureLimit
    placeholderText: Lua.tr("Add a profile signature")
    onTextEdited: root.stats.signatureError = ""
    onAccepted: if (save.enabled) root.stats.saveSignature(draft)
    Keys.onEscapePressed: root.editing = false
  }

  Text {
    objectName: "signatureNotice"
    visible: root.editing
    Layout.fillWidth: true
    text: root.stats.signatureError || Lua.tr(root.stats.signatureSupported
        ? "Other players can read this signature." : "This signature is visible only on this device.")
    color: root.stats.signatureError ? "#ffb7af" : S.Theme.mist
    style: Text.Outline
    styleColor: Qt.alpha(S.Theme.base, 0.6)
    font.pixelSize: 12
    wrapMode: Text.Wrap
  }

  RowLayout {
    visible: root.editing
    Layout.fillWidth: true
    spacing: 6
    Text {
      objectName: "signatureCount"
      Layout.fillWidth: true
      text: field.count + " / " + root.stats.signatureLimit
      color: field.invalid ? "#ffb7af" : S.Theme.mist
      font.pixelSize: 12
    }
    S.Button {
      objectName: "clearSignature"
      compact: true
      text: Lua.tr("Clear")
      enabled: !root.busy && field.text.length > 0
      onClicked: {
        field.clear()
        root.stats.signatureError = ""
        field.forceActiveFocus()
      }
    }
    S.Button {
      objectName: "cancelSignature"
      compact: true
      enabled: !root.busy
      text: Lua.tr("Cancel")
      onClicked: root.editing = false
    }
    S.Button {
      id: save
      objectName: "saveSignature"
      compact: true
      primary: true
      text: root.busy ? Lua.tr("Saving…") : Lua.tr("Save")
      enabled: root.editable && !root.busy && !field.invalid && field.draft !== root.stats.signature
      onClicked: root.stats.saveSignature(field.draft)
    }
  }
}
