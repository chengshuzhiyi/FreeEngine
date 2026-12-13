// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Fk
import Fk.Components.Settings as S

S.Page {
  id: page

  // Keep the entire lookup inside Lua. No game name is interpolated into source.
  readonly property var choices: Array.from(Lua.ev(`(function()
    local out = {}
    local packages = Fk:listUIPackages() or {}
    for name in pairs(Fk.boardgames) do
      local options = packages[name]
      if options and #options > 0 then
        table.sort(options)
        table.insert(out, { name = name, packages = options })
      end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
  end)()`) || [])

  S.StylePicker {}

  S.Panel {
    title: Lua.tr("Language")
    symbol: "language"
    gap: 8
    Flow {
      Layout.fillWidth: true
      spacing: 8
      Repeater {
        model: [
          { code: "zh_CN", label: "简体中文" },
          { code: "en_US", label: "English" },
          { code: "vi_VN", label: "Tiếng Việt" }
        ]
        S.Button {
          required property var modelData
          objectName: "language_" + modelData.code
          text: modelData.label
          primary: Config.language === modelData.code
          symbol: primary ? "check" : ""
          onClicked: Config.language = modelData.code
        }
      }
    }
    Text {
      Layout.fillWidth: true
      text: Lua.tr("Restart to apply the language change.")
      font.pixelSize: 13
      color: S.Theme.muted
      wrapMode: Text.Wrap
    }
  }

  S.Panel {
    title: Lua.tr("Game UI settings")
    symbol: "grid"
    gap: 9
    Rectangle {
      visible: !page.choices.length
      Layout.fillWidth: true
      implicitHeight: 94
      color: S.Theme.wash
      radius: 7
      Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        horizontalAlignment: Image.AlignRight
        source: S.Theme.panorama
      }
      Row {
        x: 20
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        S.Icon { name: "check"; size: 22; color: S.Theme.lightGold }
        Text {
          text: Lua.tr("Built-in interface")
          color: "#ffffff"
          font.pixelSize: 16
          font.weight: Font.DemiBold
        }
      }
    }
    Text {
      Layout.fillWidth: true
      text: page.choices.length ? Lua.tr("Your selection takes effect when you enter a room.")
            : Lua.tr("No additional interfaces installed. The built-in interface is active.")
      color: S.Theme.muted
      font.pixelSize: 14
      wrapMode: Text.Wrap
    }
    Repeater {
      model: page.choices
      ColumnLayout {
        id: game
        required property var modelData
        readonly property var options: ["default", ...modelData.packages]
        readonly property string current: Config.enabledUIPackages[modelData.name] || "default"
        Layout.fillWidth: true
        spacing: 10
        S.Divider {}
        Text {
          Layout.fillWidth: true
          text: Lua.tr(game.modelData.name)
          textFormat: Text.PlainText
          color: S.Theme.ink
          font.pixelSize: 15
          font.weight: Font.Medium
          wrapMode: Text.Wrap
        }
        Flow {
          Layout.fillWidth: true
          spacing: 8
          Repeater {
            model: game.options
            S.Button {
              required property string modelData
              width: Math.min(implicitWidth, game.width)
              text: Lua.tr(modelData)
              hint: text
              primary: modelData === (game.options.includes(game.current) ? game.current : "default")
              symbol: primary ? "check" : ""
              onClicked: {
                const next = Object.assign({}, Config.enabledUIPackages)
                next[game.modelData.name] = modelData
                Config.enabledUIPackages = next
              }
            }
          }
        }
      }
    }
  }
}
