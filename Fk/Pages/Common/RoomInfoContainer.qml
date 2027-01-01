import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Components.WaitingRoom
import Fk.Widgets as W
import LunarLtk

Item {
  id: root

  property bool viewFalse: false
  property Item scrollBarParent: parent
  property var settings: []
  property int columnCount: width >= 900 ? 3 : width >= 520 ? 2 : 1
  property color switchBackgroundColor: "transparent"
  property color switchBorderColor: "transparent"
  property int footerHeight: 44

  signal generalPoolRequested()
  signal cardPoolRequested()

  Component.onCompleted: setDataList()

  function getSettingKey(prop, mainKey) {
    const data = Lua.client.settings;
    const value = data?.[mainKey]?.[prop['_settingsKey']];
    const key = prop.title;
    if (typeof value === "boolean") {
      const tr = Lua.hasTranslate("#" + key);
      const trNeg = Lua.hasTranslate("#!" + key);
      if (tr) {
        return value ? [tr]: (trNeg ? [trNeg] : [Lua.tr(prop.title), Lua.tr(value)]);
      }
    }

    return [Lua.tr(prop.title), Lua.tr(value)];
  }

  function setDataList() {
    let _settings = [];
    const data = Lua.client.settings;
    const disabled = data.disabledPack || [];
    let cardpack = Ltk.getAllCardPack();
    cardpack = cardpack.filter(p => !disabled.includes(p));
    const gameMode = data.gameMode;
    const boardgameSettingsData = Lua.getUIDataOfSettings(gameMode, data, true);
    const gameSettingsData = Lua.getUIDataOfSettings(gameMode, data, false);

    _settings.push([Lua.tr("GameMode"), PackSync.resolveGameModeName(gameMode)]);
    _settings.push([Lua.tr("ResponseTime"), (Config.roomTimeout + 1).toString()]); // 幽默假装
    for (const group of boardgameSettingsData) {
      for (const prop of group['_children']) {
        _settings.push(getSettingKey(prop, "_game"));
      }
    }
    for (const group of gameSettingsData) {
      for (const prop of group['_children']) {
        _settings.push(getSettingKey(prop, "_mode"));
      }
    }
    // TODO：往下一堆实质都是ltk特化，其他桌游要定制呢？
    // gameMode 来自房主创建房间时的设置（经服务端转发），不可信，
    // 必须用 Lua.fn 传参，不能拼接到 Lua 代码字符串中，否则可被注入任意 Lua 代码
    const isLtkBoardgame = Lua.fn(`function(mode)
      local bg = Fk:getBoardGame(mode)
      return bg ~= nil and bg.name == "lunarltk"
    end`)(gameMode);
    if (isLtkBoardgame) {
      _settings.push([Lua.tr("General Pool"), "1"]);
      _settings.push([Lua.tr("Card Ban Info"), "1", "cards"]);
      _settings.push([Lua.tr('CardPackages'), cardpack.map(e => {
        let ret = Lua.tr(e);
        if (ret.search(/特殊牌|衍生牌/) === -1) {
          ret = "<b>" + ret + "</b>";
        }
        return ret;
      }).join('，')]);
    }
    settings = _settings;
  }

  Flickable {
    id: infoContainer

    ScrollBar.vertical: ScrollBar {
      parent: root.scrollBarParent
      anchors.top: infoContainer.top
      anchors.right: infoContainer.right
      anchors.rightMargin: -12
      anchors.bottom: infoContainer.bottom
      width: 8
    }

    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: filterBar.top
    anchors.bottomMargin: 10
    flickableDirection: Flickable.VerticalFlick
    contentHeight: roominfo.height
    clip: true

    GridLayout {
      id: roominfo
      width: parent.width
      columns: root.columnCount
      columnSpacing: 20
      rowSpacing: 4

      Repeater {
        model: root.settings

        Item {
          Layout.fillWidth: true
          Layout.preferredWidth: (roominfo.width - roominfo.columnSpacing * (root.columnCount - 1)) / root.columnCount
          Layout.columnSpan: wideRow ? root.columnCount : 1
          Layout.preferredHeight: Math.max(26, keyText.height)
          height: Math.max(26, keyText.height)
          required property var modelData
          readonly property bool cardPool: modelData[2] === "cards"
          readonly property bool pool: cardPool || modelData[0] === Lua.tr("General Pool")
          property bool wideRow: {
            const value = modelData[1];
            return typeof value === "string" && value.length > 18;
          }
          visible: {
            if (root.viewFalse) return true;
            const value = modelData[1];
            return value !== "false" && value !== "" && value !== "否";
          }

          Text {
            id: titleText
            anchors.left: parent.left
            anchors.right: keyText.left
            anchors.rightMargin: 6
            text: parent.modelData[0]
            color: '#5e5e5e'
            font.pixelSize: 16
            elide: Text.ElideRight
          }

          Text {
            id: keyText
            anchors.right: parent.right
            width: parent.wideRow ? parent.width - titleText.implicitWidth - 10
              : Math.max(parent.width * 0.45, parent.width - titleText.implicitWidth - 10)
            horizontalAlignment: Text.AlignRight
            visible: !parent.pool
            text: {
              const str = parent.modelData[1];
              if (typeof str !== "string") return "";
              if (str === "true") return Lua.tr("True");
              if (str === "false") return Lua.tr("False");
              return str;
            }
            color: '#222222'
            font.pixelSize: 16
            wrapMode: Text.WordWrap
          }

          WButton {
            visible: parent.pool
            anchors.right: parent.right
            height: 22
            width: Math.min(140, parent.width)
            text: Lua.tr(parent.cardPool ? "View Card Bans" : "View General Pool")
            textFont.pixelSize: 15
            title.color: '#e1f5f3'
            bg.radius: 10
            bg.color: '#8eb1ab'
            border.width: 0

            onClicked: parent.cardPool ? root.cardPoolRequested() : root.generalPoolRequested()
          }
        }
      }
    }
  }

  W.SwitchRow {
    id: filterBar
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    implicitHeight: root.footerHeight
    backgroundColor: root.switchBackgroundColor
    borderColor: root.switchBorderColor
    title: Lua.tr("View False Settings")

    checked: root.viewFalse
    onCheckedChanged: root.viewFalse = checked;
  }
}
