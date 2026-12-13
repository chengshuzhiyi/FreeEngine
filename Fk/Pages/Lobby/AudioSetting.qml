// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import Fk
import Fk.Components.Settings as S

S.Page {
  component VolumeRow: RowLayout {
    id: channel
    required property string label
    required property real level
    property int previousLevel: 50
    signal adjusted(int amount)
    Layout.fillWidth: true
    Layout.minimumHeight: 55
    spacing: 10

    S.Button {
      symbol: channel.level > 0 ? "volume" : "mute"
      hint: channel.label + " · " + Lua.tr(channel.level > 0 ? "Mute" : "Unmute")
      flat: true
      onClicked: {
        if (channel.level > 0) {
          channel.previousLevel = Math.max(1, Math.round(channel.level))
          channel.adjusted(0)
        } else {
          channel.adjusted(channel.previousLevel)
        }
      }
    }
    Text {
      Layout.minimumWidth: 76
      Layout.preferredWidth: 140
      text: channel.label
      font.pixelSize: 15
      color: S.Theme.ink
      wrapMode: Text.Wrap
    }
    Basic.Slider {
      id: slider
      Layout.fillWidth: true
      Layout.minimumWidth: 75
      Accessible.name: channel.label
      from: 0
      to: 100
      stepSize: 1
      snapMode: Basic.Slider.SnapAlways
      value: channel.level
      onMoved: channel.adjusted(Math.round(value))
      background: Rectangle {
        x: slider.leftPadding
        y: (slider.height - height) / 2
        width: slider.availableWidth
        height: 6
        radius: 3
        color: S.Theme.outline
        Rectangle {
          height: parent.height
          radius: 3
          width: slider.visualPosition * parent.width
          color: S.Theme.jade
        }
      }
      handle: Rectangle {
        x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
        y: (slider.height - height) / 2
        implicitWidth: 18
        implicitHeight: 18
        radius: 9
        color: slider.pressed ? S.Theme.lightGold : S.Theme.panel
        border.color: slider.visualFocus ? S.Theme.gold : S.Theme.jade
        border.width: 3
      }
    }
    Text {
      Layout.preferredWidth: 50
      horizontalAlignment: Text.AlignRight
      text: Math.round(channel.level) + "%"
      font.pixelSize: 15
      font.weight: Font.DemiBold
      color: S.Theme.jade
    }
  }

  S.Panel {
    title: Lua.tr("Volume")
    symbol: "audio"
    VolumeRow {
      label: Lua.tr("BGM Volume")
      level: Config.bgmVolume
      onAdjusted: amount => Config.bgmVolume = amount
    }
    S.Divider {}
    VolumeRow {
      label: Lua.tr("Effect Volume")
      level: Cpp.volume()
      onAdjusted: amount => Cpp.setVolume(amount)
    }
  }

  S.Panel {
    title: Lua.tr("Messages and effects")
    symbol: "message"
    S.Toggle { label: "Disable message audio"; configKey: "disableMsgAudio" }
    S.Divider {}
    S.Toggle { label: "Disable game over audio"; configKey: "disableGameOverAudio" }
    S.Divider {}
    S.Toggle { label: "Hide observer chatter"; configKey: "hideObserverChatter" }
    S.Divider {}
    S.Toggle { label: "Hide presents"; configKey: "hidePresents" }
  }
}
