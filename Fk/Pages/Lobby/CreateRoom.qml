// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Widgets as W

import LunarLtk

Item {
  id: root
  anchors.fill: parent
  property bool isChangeRoom: false
  property var config: ({})

  signal finish()

  W.SideBarSwitcher {
    id: bar
    width: 200
    height: parent.height
    model: ListModel {
      ListElement { name: "General Settings" }
      ListElement { name: "Game Mode Select" }
      ListElement { name: "Game Settings" }
      ListElement { name: "Mode Settings" }
      ListElement { name: "Package Settings" }
      ListElement { name: "Ban General Settings" }
    }
  }

  SwipeView {
    width: root.width - bar.width - 16
    x: bar.width + 16
    height: root.height - buttonBar.height - 8
    clip: true
    interactive: false
    orientation: Qt.Vertical
    currentIndex: bar.currentIndex
    RoomGeneralSettings {
      id: roomGeneralSettings
      config: root.config
      isChangeRoom: root.isChangeRoom
      onSettingsUpdated: {
        boardgameSettings.updateSettingsUI();
        gameModeSettings.updateSettingsUI();
        root.updateFeasible();
      }
    }
    GameModeSelectPage {
      id: gameModeSelectPage
      onRequestDownload: (packs) => {
        root.finish();
        App.enterNewPage(Qt.createComponent("Fk.Pages.Common", "PackageDownload"),
                         { pendingSummary: packs, syncMode: true });
      }
      onGameModeChanged: {
        roomGeneralSettings.refreshGameMode(gameMode);
        const getUIData = Lua.fn("GetUIDataOfSettings");
        const boardgameName = Lua.fn(`function(modeName)
          local bg = Fk:getBoardGame(modeName)
          return bg and bg.name or "lunarltk"
        end`)(gameMode);

        const boardgameConf = Db.getModeSettings(boardgameName);
        const gameModeConf = Db.getModeSettings(boardgameName + ':' + gameMode);
        const config = {
          playerNum: roomGeneralSettings.playerNum,
          timeout: Config.preferredTimeout,
          gameMode,
          _game: boardgameConf,
          _mode: gameModeConf,
        };
        root.config = config;

        let needcopy = false;

        const boardgameSettingsData = getUIData(gameMode, config, true);
        const gameSettingsData = getUIData(gameMode, config, false);
        needcopy = needcopy || !!boardgameSettingsData.find(v => v["_needcopy"])
          || !!gameSettingsData.find(v => v["_needcopy"]);

        boardgameSettings.configName = boardgameName;
        boardgameSettings.gameModeName = gameMode;
        // boardgameSettings.config = config;
        boardgameSettings.needcopy = needcopy;
        boardgameSettings.loadSettingsUI(boardgameSettingsData);

        gameModeSettings.configName = `${boardgameName}:${gameMode}`;
        gameModeSettings.gameModeName = gameMode;
        // gameModeSettings.config = config;
        gameModeSettings.needcopy = needcopy;
        gameModeSettings.loadSettingsUI(gameSettingsData);

        root.updateFeasible();
      }
    }
    LuaSettingsPage {
      id: boardgameSettings
      isBoardgame: true
      config: root.config
      onSettingsUpdated: {
        boardgameSettings.updateSettingsUI();
        gameModeSettings.updateSettingsUI();
        root.updateFeasible();
      }
    }
    LuaSettingsPage {
      id: gameModeSettings
      isBoardgame: false
      config: root.config
      onSettingsUpdated: {
        boardgameSettings.updateSettingsUI();
        gameModeSettings.updateSettingsUI();
        root.updateFeasible();
      }
    }
    Item {
      RoomPackageSettings {
        anchors.fill: parent
      }
    }
    BanGeneralSetting {}
  }

  Rectangle {
    id: buttonBar
    anchors.left: bar.right
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 8
    height: 56 - 8
    color: "transparent"
    RowLayout {
      width: parent.width * 0.5
      height: parent.height
      anchors.centerIn: parent
      // anchors.rightMargin: 8
      spacing: 16
      W.ButtonContent {
        id: okButton
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        text: Lua.tr("OK")
        onClicked: {
          Config.saveConf();
          root.finish();
          App.setBusy(true);
          let k, arr;

          let disabledGenerals = [];
          for (k in Config.curScheme.banPkg) {
            arr = Config.curScheme.banPkg[k];
            if (arr.length !== 0) {
              const generals = Ltk.getGenerals(k);
              if (generals.length !== 0) {
                disabledGenerals.push(...generals.filter(g => !arr.includes(g)));
              }
            }
          }
          for (k in Config.curScheme.normalPkg) {
            arr = Config.curScheme.normalPkg[k] ?? [];
            if (arr.length !== 0)
            disabledGenerals.push(...arr);
          }

          let disabledPack = Config.curScheme.banCardPkg.slice();
          for (k in Config.curScheme.banPkg) {
            if (Config.curScheme.banPkg[k].length === 0)
            disabledPack.push(k);
          }
          const extToPacks = Ltk.getPackagesByExtension();
          const disableExtension = (ext) => {
            if (!disabledPack.includes(ext)) disabledPack.push(ext);
            const subs = extToPacks[ext];
            if (subs) {
              for (const s of subs) {
                if (!disabledPack.includes(s)) disabledPack.push(s);
              }
            }
          };

          Config.serverHiddenPacks.forEach(disableExtension);

          // 本地缺失、未启用或版本与服务器不一致的扩展包，其下属包全部禁用，
          // 避免房间抽到本机无法展示的武将/卡牌
          if (Config.serverPackSyncSupported) {
            const installed = {};
            for (const e of Config.installedPacks()) installed[e.name] = e;
            Config.serverPackCatalog.forEach(p => {
              const local = installed[p.name];
              const enabled = local && (local.enabled === 1
                || local.enabled === "1" || local.enabled === true);
              if (!enabled || (p.hash && local.hash && local.hash !== p.hash))
                disableExtension(p.name);
            });
          }

          const gameMode = Config.preferedMode;
          // 验证游戏模式是否存在，防止创建不存在的游戏模式
          const isValidMode = Lua.fn(`function(modeName)
            return Fk.game_modes[modeName] ~= nil
          end`)(gameMode);
          if (!isValidMode) {
            App.setBusy(false);
            App.showToast(Lua.tr("Invalid game mode"));
            return;
          }

          const boardgameName = Lua.fn(`function(modeName)
            local bg = Fk:getBoardGame(modeName)
            return bg and bg.name or "lunarltk"
          end`)(gameMode);
          const boardgameConf = Db.getModeSettings(boardgameName);
          const gameModeConf = Db.getModeSettings(boardgameName + ":" + gameMode);

          // 过滤房间名，防止SQL注入
          const filteredRoomName = Db.sanitizeRoomName(roomGeneralSettings.roomName);

          ClientInstance.notifyServer(root.isChangeRoom ? "ChangeRoom" : "CreateRoom", [
            filteredRoomName, roomGeneralSettings.playerNum,
            Config.preferredTimeout, {
              gameMode,
              roomName: filteredRoomName,
              password: roomGeneralSettings.roomPassword,
              _game: boardgameConf,
              _mode: gameModeConf,
              disabledPack: disabledPack,
              disabledGenerals: boardgameName === "lunarltk" ? disabledGenerals : [],
            }
          ]);
        }
      }

      W.ButtonContent {
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        text: Lua.tr("Cancel")
        onClicked: {
          root.finish();
        }
      }
    }
  }

  function updateFeasible() {
    okButton.enabled = !!Lua.fn(`function(modeName, settings)
      local mode = Fk.game_modes[modeName]
      return mode and mode:feasible(settings)
    end`)(gameModeSelectPage.gameMode, boardgameSettings.config)
  }
}
