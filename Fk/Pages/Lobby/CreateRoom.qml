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
      ListElement { name: "Ban Card Settings" }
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
    Loader {
      active: SwipeView.isCurrentItem
      sourceComponent: active ? Qt.createComponent("LunarLtk.Pages", "CardBanOverview") : null
    }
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
          if (Config.usingCloudScheme && Config.isCurrentCloudSlotDirty()) {
            const cloudPayload = Config.cloneBanScheme(Config.curScheme);
            if (!cloudPayload.name) {
              cloudPayload.name = Lua.tr("Cloud Slot") + " " + Config.currentCloudSlot;
            }
            Config.saveCloudBanScheme(Config.currentCloudSlot, cloudPayload);
          }
          let k, arr;

          const gameMode = Config.preferedMode;
          // 按需同步模式下，先校验服务器是否确实安装了该模式（防止选择跨服残留的本地模式开房）
          if (Config.serverPackSyncSupported && !PackSync.isModeAllowedOnServer(gameMode)) {
            App.showToast(PackSync.tr("PackSyncModeNotOnServer"));
            return;
          }
          // 验证游戏模式是否存在，防止创建不存在的游戏模式
          const isValidMode = Lua.fn(`function(modeName)
            return Fk.game_modes[modeName] ~= nil
          end`)(gameMode);
          if (!isValidMode) {
            if (Config.serverPackSyncSupported) {
              const modeMissing = PackSync.missingPacksForMode(gameMode);
              if (modeMissing.length > 0) {
                PackSync.promptMissingPacks({
                  reason: "create_room",
                  gameMode: gameMode,
                  packs: modeMissing,
                });
                return;
              }
            }
            App.showToast(Lua.tr("Invalid game mode"));
            return;
          }

          const boardgameName = Lua.fn(`function(modeName)
            local bg = Fk:getBoardGame(modeName)
            return bg and bg.name or "lunarltk"
          end`)(gameMode);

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
          Config.serverHiddenPacks.forEach(p => {
            if (!disabledPack.includes(p)) {
              disabledPack.push(p);
            }
          });

          // 禁将方案可能记录了本机已卸载的包，这些包不能继续启用
          if (boardgameName === "lunarltk") {
            const localGeneral = Ltk.getAllGeneralPack();
            const localCard = Ltk.getAllCardPack();
            const known = {};
            for (const p in Config.curScheme.banPkg) known[p] = true;
            for (const p in Config.curScheme.normalPkg) known[p] = true;
            for (const p of Config.curScheme.banCardPkg) known[p] = true;
            for (const p in known) {
              if (!localGeneral.includes(p) && !localCard.includes(p)
                  && !disabledPack.includes(p))
                disabledPack.push(p);
            }
          }

          // 玩家自己的禁将/禁包方案只对三国杀生效，独立桌游沿用其自身设置
          const manualDisabledPack = boardgameName === "lunarltk" ? disabledPack.slice() : [];

          // 按需同步模式：服务器有而本机缺失的“可选”扩展（桌游 DLC / 三国杀额外扩展）
          // 自动加入禁用表；强制项（模式所属扩展、依赖、requiredPacks）缺失时才提示下载。
          // 这样只装了基础包的玩家也能开房，不必下载服务器上的全部扩展。
          const autoDisabled = Config.serverPackSyncSupported
            ? PackSync.collectAutoDisabledPacks(gameMode, manualDisabledPack)
            : [];

          let finalDisabledPack = manualDisabledPack.slice();
          autoDisabled.forEach(p => {
            if (!finalDisabledPack.includes(p)) {
              finalDisabledPack.push(p);
            }
          });

          // 禁将方案默认启用所有包；服务器目录里本机未加载的卡牌/武将子包一律禁用，
          // 否则房间会启用本机并不存在的武将/卡牌，缺失提示也会误报。
          if (Config.serverPackSyncSupported) {
            const loaded = {};
            for (const p of Ltk.getAllGeneralPack()) loaded[p] = true;
            for (const p of Ltk.getAllCardPack()) loaded[p] = true;
            for (const e of Config.serverPackCatalog) {
              const sps = Array.isArray(e.packages) ? e.packages : [];
              for (const sp of sps) {
                if (!sp || !sp.name) continue;
                // 只处理卡牌/武将子包：同名的特殊包（如 gamemode）会被展开禁用整个扩展
                if (sp.type !== "card" && sp.type !== "general") continue;
                if (loaded[sp.name]) continue;
                if (!finalDisabledPack.includes(sp.name))
                  finalDisabledPack.push(sp.name);
              }
            }
            // 反向兜底：本机已加载、但服务器目录里既没有对应扩展也没有同名子包的包同样禁用（没写extensionName）
            for (const p in loaded) {
              if (!PackSync.isPackAllowedOnServer(p) && !finalDisabledPack.includes(p))
                finalDisabledPack.push(p);
            }
          }

          // 子包全部被禁用的扩展，也把扩展名加入禁用表
          finalDisabledPack = PackSync.expandFullyDisabledExtensions(finalDisabledPack);

          // 创建/修改房间前校验强制扩展包完整性（模式所属扩展、依赖与 requiredPacks）
          if (Config.serverPackSyncSupported) {
            const check = PackSync.missingPacksForRoom(gameMode, finalDisabledPack);
            if (check.packs.length > 0) {
              PackSync.promptMissingPacks({
                reason: "create_room",
                gameMode: gameMode,
                packs: check.packs,
                hasCardIdAlignmentExtra: check.hasCardIdAlignmentExtra,
                cardIdAlignmentPacks: check.cardIdAlignmentPacks,
                cardIdAlignmentTriggerPacks: check.cardIdAlignmentTriggerPacks,
              });
              return;
            }
            if (PackSync.hasUnlistedCardPackRisk(gameMode, finalDisabledPack)) {
              App.showToast(PackSync.tr("PackSyncUnlistedCardRestart"));
              return;
            }
          }

          root.finish();
          App.setBusy(true);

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
              // FIXME 暂且拿他俩没办法
              disabledPack: finalDisabledPack,
              disabledGenerals: boardgameName === "lunarltk" ? disabledGenerals : [],
              disabledCards: boardgameName === "lunarltk" ? Config.disabledCards.slice() : [],
              // 仅传白名单包名，整包禁用已由 disabledPack 表示。
              generalWhitelistPacks: boardgameName === "lunarltk"
                ? Object.keys(Config.curScheme.banPkg).filter(p => Config.curScheme.banPkg[p].length > 0) : [],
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
