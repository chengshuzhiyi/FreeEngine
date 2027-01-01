// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Components.Common
import Fk.Components.WaitingRoom
import Fk.Widgets as W

import LunarLtk

W.PageBase {
  id: roomScene
  objectName: "WaitingRoom"

  property int playerNum: 0
  property bool viewFalse: false
  onViewFalseChanged: roominfo.refresh()

  property bool isAllReady: false
  property bool canAddRobot: false
  property bool canChangeRoom: false
  property bool isOwner: false
  property bool isFull: false
  property bool isReady: false
  property bool canKickOwner: false
  property bool playersAltered: false // 有人加入或离开房间
  property bool _loadingPlayers: false // loadPlayerData 批量装载期间抑制中途副作用
  property var roomMissingPacks: []
  property bool roomHasCardIdExtra: false
  property var roomCardIdAlignmentPacks: []
  property var roomCardIdAlignmentTriggerPacks: []
  property bool roomUnlistedCardRisk: false
  property int roomUnlistedCardCount: 0
  property string currentGameMode: ""

  function refreshRoomMissingPacks() {
    if (!Config.serverPackSyncSupported) {
      roomMissingPacks = [];
      roomHasCardIdExtra = false;
      roomCardIdAlignmentPacks = [];
      roomCardIdAlignmentTriggerPacks = [];
      roomUnlistedCardRisk = false;
      roomUnlistedCardCount = 0;
      return;
    }
    const data = (PackSync.roomSettings && PackSync.roomSettings.gameMode)
      ? PackSync.roomSettings
      : (Lua.client ? Lua.client.settings : null);
    if (!data || !data.gameMode) {
      roomMissingPacks = [];
      roomHasCardIdExtra = false;
      roomCardIdAlignmentPacks = [];
      roomCardIdAlignmentTriggerPacks = [];
      roomUnlistedCardRisk = false;
      roomUnlistedCardCount = 0;
      return;
    }
    currentGameMode = data.gameMode;
    const disabledPack = PackSync.normalizeDisabledPack(data.disabledPack);
    const check = PackSync.missingPacksForRoom(data.gameMode, disabledPack);
    roomMissingPacks = check.packs;
    roomHasCardIdExtra = check.hasCardIdAlignmentExtra;
    roomCardIdAlignmentPacks = check.cardIdAlignmentPacks || [];
    roomCardIdAlignmentTriggerPacks = check.cardIdAlignmentTriggerPacks || [];
    roomUnlistedCardCount = PackSync.loadedUnlistedCardPacks().length;
    roomUnlistedCardRisk = PackSync.hasUnlistedCardPackRisk(data.gameMode, disabledPack);
    if (check.packs.length > 0) {
      // 便于排查：若这里 disabled 数量为 0，说明服务端回显的房间设置里丢失了禁用表
      console.log("[PackSync] 房间缺失扩展包：", data.gameMode,
        "disabled =", disabledPack.length, "missing =", check.packs.length,
        "catalog =", (Config.serverPackCatalog || []).length);
    }
  }

  Connections {
    target: PackSync
    function onRevisionChanged() {
      roomScene.refreshRoomMissingPacks();
    }
  }

  readonly property bool isRoomObserver: Config.observing
  property alias areaHandler: globalTapHandler
  property alias menuButton: menuButton
  signal menuButtonClicked()

  onPlayersAlteredChanged: {
    if (playersAltered) {
      checkCanAddRobot();
      playersAltered = false;
    }
  }

  onIsOwnerChanged: {
    if (!_loadingPlayers && isOwner && !isFull && !isRoomObserver) {
      addInitComputers();
    }
  }

  onIsAllReadyChanged: {
    if (!isAllReady) {
      canKickOwner = false;
      kickOwnerTimer.stop();
    } else {
      Backend.playSound("./audio/system/ready");
      kickOwnerTimer.start();
    }
  }

  Timer {
    id: opTimer
    interval: 1000
  }

  Timer {
    id: kickOwnerTimer
    interval: 15000
    onTriggered: {
      canKickOwner = true;
    }
  }

  Rectangle {
    id: roomSettings

    x: 40
    y: 40

    color: "snow"
    opacity: 0.8
    radius: 6
    width: 260
    height: parent.height - 80

    Flickable {
      id: flickableContainer
      ScrollBar.vertical: ScrollBar {}
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 10
      flickableDirection: Flickable.VerticalFlick
      width: parent.width - 10
      anchors.bottom: filterBar.top
      anchors.bottomMargin: 4
      contentHeight: roominfo.height
      clip: true

      Text {
        id: roominfo
        font.pixelSize: 16
        width: parent.width
        wrapMode: TextEdit.WordWrap
        function refresh() {
          const data = Lua.client ? Lua.client.settings : null;
          if (!data) return;
          const disabled = data.disabledPack || [];
          let cardpack = Ltk.getAllCardPack();
          cardpack = cardpack.filter(p => !disabled.includes(p));
          const gameMode = data.gameMode;
          const boardgameSettingsData = Lua.getUIDataOfSettings(gameMode, data, true);
          const gameSettingsData = Lua.getUIDataOfSettings(gameMode, data, false);

          let retText = Lua.tr("GameMode") + "：" + PackSync.resolveGameModeName(gameMode) + "<br />"
            + Lua.tr("ResponseTime") + "：<b>" + Config.roomTimeout + "</b><br />";

          // 默认隐藏关闭项、空值以及依赖其他选项开启才有效的项
          const shouldHide = (prop, mainKey) => {
            if (roomScene.viewFalse) return false;
            if (prop.visible === false) return true;
            if (prop.enabled === false) return true;
            const value = data?.[mainKey]?.[prop['_settingsKey']];
            if (value === false || value === undefined || value === null) return true;
            const raw = String(value);
            if (raw === "" || raw === "false" || raw === "nil" || raw === "否") return true;
            const translated = Lua.tr(raw);
            return translated === "" || translated === "false" || translated === "False" || translated === "否";
          };
          const appendSettings = (groups, mainKey) => {
            for (const group of groups) {
              if (!roomScene.viewFalse && group.visible === false) continue;
              for (const prop of group['_children']) {
                if (shouldHide(prop, mainKey)) continue;
                const value = data?.[mainKey]?.[prop['_settingsKey']];
                const shown = typeof value === "boolean"
                  ? Lua.tr(value ? "True" : "False") : Lua.tr(value);
                retText += `${Lua.tr(prop.title)}:<b>${shown}</b><br />`;
              }
            }
          };
          appendSettings(boardgameSettingsData, "_game");
          appendSettings(gameSettingsData, "_mode");

          retText += Lua.tr('CardPackages') + cardpack.map(e => {
            let ret = Lua.tr(e);
            // TODO: 这种东西最好还是变量名规范化= =
            if (ret.search(/特殊牌|衍生牌/) === -1) {
              ret = "<b>" + ret + "</b>";
            }
            return ret;
          }).join('，');

          text = retText;
        }

        Component.onCompleted: refresh();
      }
    }

    Item {
      id: filterBar
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 34

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.right: viewFalseSwitch.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: Lua.tr("View False Settings")
        font.pixelSize: 13
        color: "#5e5e5e"
        elide: Text.ElideRight
      }

      Switch {
        id: viewFalseSwitch
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        checked: roomScene.viewFalse
        onCheckedChanged: roomScene.viewFalse = checked
      }
    }
  }

  ListModel {
    id: photoModel
  }

  ListModel {
    id: observerModel
  }

  W.PopupLoader {
    id: room_drawer
    padding: 0
    width: Config.winWidth * 0.80
    height: Config.winHeight * 0.95
    anchors.centerIn: parent
  }

  W.PopupLoader {
    id: inviteDialog
    padding: 0
    width: Config.winWidth * 0.45
    height: Config.winHeight * 0.55
    anchors.centerIn: parent
  }

  ColumnLayout {
    id: inviteNotificationArea
    anchors.right: observeArea.left
    anchors.top: parent.top
    anchors.topMargin: 100
    anchors.rightMargin: 20
    spacing: 12
    width: 280
    z: 999
  }

  GridLayout {
    id: roomArea

    anchors.left: roomSettings.right
    anchors.leftMargin: 40
    anchors.right: observeArea.left
    anchors.rightMargin: 10
    y: 40
    height: roomScene.height - 80

    columns: 5
    rowSpacing: -60
    columnSpacing: Math.min(-20, (width - 131 * 5) / (columns - 1))

    Repeater {
      id: photos
      model: photoModel
      WaitingPhoto {
        playerid: model.id
        general: model.avatar
        avatar: model.avatar
        screenName: model.screenName
        kingdom: "unknown"
        seatNumber: model.seatNumber
        dead: false
        surrendered: false
        isOwner: model.isOwner
        ready: model.ready
        opacity: model.sealed ? 0 : 1
        winGame: model.win
        runGame: model.run
        totalGame: model.total
        gameTime: model.gameTime

        onClicked: {
          if (photoMenu.visible){
            photoMenu.close();
          } else if (model.screenName !== "") {
            photoMenu.open();
          } else if (!model.sealed && !roomScene.isRoomObserver) {
            openInviteDialog();
          }
        }

        onRightClicked: clicked(this);

        Menu {
          id: photoMenu
          y: 64
          width: parent.width * 0.8

          onAboutToShow: {
            flowerButton.enabled = true;
            eggButton.enabled = true;
            wineButton.enabled = Math.random() < 0.3;
            shoeButton.enabled = Math.random() < 0.3;
          }

          W.ButtonContent {
            id: flowerButton
            text: Lua.tr("Give Flower")
            icon.source: SkinBank.pixAnimDir + "/flower/egg3"
            onClicked: {
              enabled = false;
              roomScene.givePresent("Flower", model.id);
              photoMenu.close();
            }
          }

          W.ButtonContent {
            id: eggButton
            text: Lua.tr("Give Egg")
            icon.source: SkinBank.pixAnimDir + "/egg/egg"
            onClicked: {
              enabled = false;
              if (Math.random() < 0.03) {
                roomScene.givePresent("GiantEgg", model.id);
              } else {
                roomScene.givePresent("Egg", model.id);
              }
              photoMenu.close();
            }
          }

          W.ButtonContent {
            id: wineButton
            text: Lua.tr("Give Wine")
            icon.source: SkinBank.pixAnimDir + "/wine/shoe"
            onClicked: {
              enabled = false;
              roomScene.givePresent("Wine", model.id);
              photoMenu.close();
            }
          }

          W.ButtonContent {
            id: shoeButton
            text: Lua.tr("Give Shoe")
            icon.source: SkinBank.pixAnimDir + "/shoe/shoe"
            onClicked: {
              enabled = false;
              roomScene.givePresent("Shoe", model.id);
              photoMenu.close();
            }
          }

          W.ButtonContent {
            id: blockButton
            text: {
              const name = model.screenName;
              const blocked = !Config.blockedUsers.includes(name);
              return blocked ? Lua.tr("Block Chatter") : Lua.tr("Unblock Chatter");
            }
            enabled: model.id !== Self.id && model.id > 0 // 旁观屏蔽不了正在被旁观的人
            onClicked: {
              const name = model.screenName;
              const idx = Config.blockedUsers.indexOf(name);
              if (idx === -1) {
                if (name === "") return;
                Config.blockedUsers.push(name);
              } else {
                Config.blockedUsers.splice(idx, 1);
              }
              Config.blockedUsersChanged();
            }
          }

          W.ButtonContent {
            id: kickButton
            text: Lua.tr("Kick From Room")
            enabled: {
              if (!roomScene.isOwner) return false;
              if (model.id === Self.id) return false;
              if (model.id < -1) {
                const { minComp, curComp } = Lua.getCompNum();
                return curComp > minComp;
              }
              return true;
            }
            onClicked: {
              // 傻逼qml喜欢加1.0
              // FIXME 留下image
              Cpp.notifyServer("KickPlayer", Math.floor(model.id));
              photoMenu.close();
            }
          }
        }
      }
    }
  }

  Rectangle {
    id: observeArea
    width: 100

    anchors.right: parent.right
    anchors.rightMargin: 40
    y: 40
    height: roomScene.height - 120

    color: observerModel.count > 0 ? "snow" : "transparent"
    opacity: 0.8
    radius: 6

    Column {
      id: observerCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: 8
      spacing: 8

      Item {
        width: parent.width
        height: 32
        WButton {
          id: menuButton
          bg.color: "snow"
          anchors.horizontalCenter: parent.horizontalCenter
          width: 90
          height: 30
          title.color: "black"
          text: Lua.tr("Menu")
          textFont.pixelSize: 18
          onClicked: roomScene.menuButtonClicked()
        }
      }

      // Text {
      //   width: parent.width
      //   text: "%1 (%2)".arg(Lua.tr("Observe")).arg(observerModel.count)
      //   font.pixelSize: 16
      //   font.bold: true
      //   horizontalAlignment: Text.AlignHCenter
      // }

      Flickable {
        id: observerFlickable
        width: parent.width
        contentHeight: observerListView.height + 15
        height: Math.min(observeArea.height - 140, contentHeight)
        clip: true

        ListView {
          id: observerListView
          model: observerModel
          anchors.right: parent.right
          anchors.rightMargin: 25
          width: 54
          y: 4
          height: model.count * (54 + spacing) - 5
          spacing: 15

          delegate: WAvatar {
            width: selected ? 64 : 54
            height: selected ? 64 : 54
            playerid: model.id
            avatar: model.avatar
            screenName: model.screenName
            visible: model.screenName !== ""
          }

          add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; easing.type: Easing.OutCubic; duration: 200 }
            NumberAnimation { property: "scale"; from: 0.5; to: 1; easing.type: Easing.OutBack; duration: 200 }
          }

          remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; easing.type: Easing.InCubic; duration: 200 }
          }

          move: Transition {
            NumberAnimation { properties: "y"; easing.type: Easing.OutCubic; duration: 200 }
          }

          displaced: Transition {
            NumberAnimation { properties: "y"; easing.type: Easing.OutCubic; duration: 200 }
          }
        }
      }
    }

    ObserveButton {
      id: observeButton
      width: 62
      height: 34
      anchors.horizontalCenter: parent.horizontalCenter
      y: observerFlickable.y + observerFlickable.height + 10
      visible: {
        if (roomScene.isRoomObserver) return false;
        let num = 0;
        for (let i = 0; i < photoModel.count; i++) {
          const item = photoModel.get(i);
          if (item && !item.sealed && item.id > 0) {
            num += 1;
          }
        }
        return num > 1
      }
      onClicked: {
        Cpp.notifyServer("SwitchToObserver", "");
      }
    }
  }

  Rectangle {
    id: missingPacksBanner
    visible: Config.serverPackSyncSupported
      && (roomScene.roomMissingPacks.length > 0 || roomScene.roomUnlistedCardRisk)
    z: 18
    anchors.left: roomArea.left
    anchors.right: roomArea.right
    anchors.top: parent.top
    anchors.topMargin: 4
    height: Math.max(38, waitBannerRow.implicitHeight + 8)
    radius: 8
    color: "#F5FFFBEB"
    border.color: "#F59E0B"
    border.width: 1

    RowLayout {
      id: waitBannerRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: 12
      anchors.rightMargin: 8
      spacing: 10

      Text {
        Layout.fillWidth: true
        text: roomScene.roomUnlistedCardRisk
          ? PackSync.tr("PackSyncUnlistedCardRestartBanner").arg(roomScene.roomUnlistedCardCount)
          : PackSync.tr("PackSyncWaitingBanner").arg(roomScene.roomMissingPacks.length)
        font.pixelSize: 13
        font.bold: true
        color: "#92400E"
        elide: Text.ElideRight
      }

      PackActionButton {
        visible: !roomScene.roomUnlistedCardRisk
        compact: true
        primary: true
        accentColor: "#D97706"
        text: PackSync.tr("PackSyncViewAndDownload")
        Layout.preferredWidth: implicitWidth
        Layout.minimumWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        onClicked: {
          PackSync.promptMissingPacks({
            reason: roomScene.isRoomObserver ? "observe_waiting" : "ready",
            gameMode: roomScene.currentGameMode,
            packs: roomScene.roomMissingPacks,
            hasCardIdAlignmentExtra: roomScene.roomHasCardIdExtra,
            cardIdAlignmentPacks: roomScene.roomCardIdAlignmentPacks,
            cardIdAlignmentTriggerPacks: roomScene.roomCardIdAlignmentTriggerPacks,
          });
        }
      }
    }
  }

  WBanner {
    id: observerHint
    width: 235
    anchors {
      left: roomArea.left
      bottom: roomArea.bottom
      bottomMargin: roomScene.isRoomObserver ? 15 : -200
    }
    text: Lua.tr("Waiting for game to start")

    Behavior on anchors.bottomMargin {
      NumberAnimation { easing.type: Easing.OutCubic; duration: 300 }
    }
  }

  MouseArea {
    id: globalTapHandler
    anchors.fill: parent
    visible: false
    z: 20
    property var tmpItem
    property var tmpZ
    property var tmpParent
    property var tmpX
    property var tmpY
    onClicked: closeItem()
    function show(item) {
      item?.show()
      tmpItem = item;
      tmpZ = item.z;
      tmpParent = item.parent;
      tmpX = item.x;
      tmpY = item.y;
      const newPos = item.parent.mapToItem(roomScene, item.x, item.y);
      item.parent = roomScene;
      item.x = newPos.x;
      item.y = newPos.y;
      item.z = z + 1;
      visible = true;
    }
    function closeItem() {
      if (tmpItem) {
        tmpItem.parent = tmpParent;
        tmpItem.x = tmpX;
        tmpItem.y = tmpY;
        tmpItem.z = tmpZ;
        tmpItem?.close();
        tmpItem = null;
        tmpZ = null;
        tmpParent = null;
        tmpX = null;
        tmpY = null;
      }
      visible = false
    }
  }

  Danmu {
    id: danmu
    width: parent.width
  }

  RowLayout {
    anchors.right: observeArea.left
    anchors.rightMargin: 20
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 40

    W.ButtonContent {
      text: Lua.tr("Take Seat")
      visible: roomScene.isRoomObserver && !isFull
      enabled: !isFull
      onClicked: {
        Cpp.notifyServer("SwitchToPlayer", "");
      }
    }

    W.ButtonContent{
      visible: isOwner && canChangeRoom
      text: Lua.tr("Change Room Config")
      onClicked: {
        room_drawer.sourceComponent =
          Qt.createComponent("../Lobby/CreateRoom.qml");
        room_drawer.item.isChangeRoom = true;
        room_drawer.open();
        Config.observing = false;
        Config.replaying = false;
      }
    }

    W.ButtonContent {
      text: Lua.tr("Chat")
      font.pixelSize: 28
      onClicked: Mediator.notify(this, Command.IWantToChat);
    }

    W.ButtonContent {
      id: kickOwner
      text: Lua.tr("Kick Owner")
      visible: canKickOwner && isFull && !isOwner && !roomScene.isRoomObserver
      onClicked: {
        for (let i = 0; i < playerNum; i++) {
          let item = photoModel.get(i);
          if (item.isOwner) {
            // 傻逼qml喜欢加1.0
            Cpp.notifyServer("KickPlayer", Math.floor(item.id));
          }
        }
      }
    }

    Item {
      Layout.preferredWidth: childrenRect.width
      Layout.preferredHeight: childrenRect.height
      W.ButtonContent {
        text: isReady ? Lua.tr("Cancel Ready") : Lua.tr("Ready")
        visible: !isOwner && !roomScene.isRoomObserver
        enabled: !opTimer.running && !roomScene.roomUnlistedCardRisk
        onClicked: {
          if (roomScene.roomUnlistedCardRisk) {
            App.showToast(PackSync.tr("PackSyncUnlistedCardRestart"));
            return;
          }
          opTimer.start();
          Cpp.notifyServer("Ready", "");
        }
      }

      W.ButtonContent {
        text: Lua.tr("Add Robot")
        visible: isOwner && !isFull
        enabled: Config.serverFeatures.includes("AddRobot") && canAddRobot
        onClicked: {
          Cpp.notifyServer("AddRobot", "");
        }
        onPressAndHold: { // 长按以机器人补全
          for (let i = 0; i < playerNum; i++) {
            if (!canAddRobot) break;
            Cpp.notifyServer("AddRobot", "");
          }
        }
      }

      W.ButtonContent {
        text: Lua.tr("Start Game")
        visible: isOwner && isFull && !Config.observing
        enabled: isAllReady && !opTimer.running && !roomScene.roomUnlistedCardRisk
        onClicked: {
          if (roomScene.roomUnlistedCardRisk) {
            App.showToast(PackSync.tr("PackSyncUnlistedCardRestart"));
            return;
          }
          opTimer.start();
          Cpp.notifyServer("StartGame", "");
        }
      }
    }
  }

  function sendDanmu(msg) {
    danmu.sendLog(msg);
    ClientInstance.notifyServer(
      "Chat",
      {
        type: 2,
        msg: msg,
      }
    );
  }

  // TODO 扬了这玩意
  function givePresent(tp, pid) {
    ClientInstance.notifyServer(
      "Chat",
      {
        type: 2,
        msg: "$@" + tp + ":" + pid
      }
    );
  }


  function getPhotoModel(id) {
    for (let i = 0; i < playerNum; i++) {
      const item = photoModel.get(i);
      if (item.id === id) {
        return item;
      }
    }
    return undefined;
  }

  function getPhoto(id) {
    for (let i = 0; i < playerNum; i++) {
      const item = photoModel.get(i);
      if (item.id === id) {
        return photos.itemAt(i);
      }
    }
    return undefined;
  }

  function getPhotoOrObserver(id) {
    const photo = getPhoto(id);
    if (photo) return photo;
    const children = observerListView.contentItem.children;
    for (let i = 0; i < children.length; i++) {
      if (children[i].playerid === id) {
        return children[i];
      }
    }
    return undefined;
  }

  function checkCanAddRobot() {
    if (!Config.serverFeatures.includes("AddRobot")) {
      canAddRobot = false;
      return;
    }
    let num = null;
    try {
      num = Lua.getCompNum();
    } catch (e) {
      console.warn("获取房间人数上限失败：" + e);
    }
    if (!num || typeof num.maxComp !== "number" || typeof num.curComp !== "number") {
      // 拿不到模式的人机上限时不阻断房主添加 AI，避免按钮永久置灰
      canAddRobot = !isFull;
      return;
    }
    canAddRobot = num.maxComp > num.curComp;
  }

  function addInitComputers() {
    const num = Lua.getCompNum();
    const min = num.minComp;
    const cur = num.curComp;
    const robotsToAdd = Math.max(0, min - cur);
    for (let i = 0; i < robotsToAdd; i++) {
      Cpp.notifyServer("AddRobot", "");
    }
  }

  function checkAllReady() {
    if (playerNum <= 0 || photoModel.count < playerNum) {
      roomScene.isAllReady = false;
      return;
    }
    let allReady = true;
    for (let i = 0; i < playerNum; i++) {
      const item = photoModel.get(i);
      if (!item || item.id === -1 || (!item.isOwner && !item.ready)) {
        allReady = false;
        break;
      }
    }
    roomScene.isAllReady = allReady;

    if (!_loadingPlayers && roomScene.isAllReady && roomScene.isOwner && !isRoomObserver
        && Cpp.quickStartMode && !roomScene.roomUnlistedCardRisk) {
      Cpp.notifyServer("StartGame", "");
    }
  }

  function updateGameData(sender, data) {
    const id = data[0];
    const total = data[1];
    const win = data[2];
    const run = data[3];
    const photo = getPhotoModel(id);
    if (photo) {
      photo.total = total;
      photo.win = win;
      photo.run = run;
    }
  }

  function setRoomOwner(sender, data) {
    // jsonData: int uid of the owner
    const uid = data[0];

    roomScene.isOwner = (Self.id === uid);

    for (let i = 0; i < photoModel.count; i++) {
      const item = photoModel.get(i);
      if (item && item.isOwner && item.id !== uid) {
        item.isOwner = false;
      }
    }

    const model = getPhotoModel(uid);
    if (typeof(model) !== "undefined") {
      model.isOwner = true;
    }

    checkAllReady();
  }

  function readyChanged(sender, data) {
    const id = data[0];
    const ready = (id < 0) ? true : !!data[1];

    if (id === Self.id) {
      roomScene.isReady = ready;
    }

    const model = getPhotoModel(id);
    if (typeof(model) !== "undefined") {
      model.ready = ready;
      checkAllReady();
    }
  }

  function addPlayer(sender, data) {
    // jsonData: int id, string screenName, string avatar, bool ready, int gameTime
    const uid = data[0];
    const name = data[1];
    const avatar = data[2];
    const ready = (uid < 0) ? true : !!data[3];
    const gameTime = data[4] ?? 0;

    // 防重：同一玩家已在座位表中时就地更新，不重复占座
    const existing = getPhotoModel(uid);
    if (typeof(existing) !== "undefined") {
      existing.screenName = name;
      existing.general = avatar;
      existing.avatar = avatar;
      existing.ready = ready;
      existing.sealed = false;
      existing.gameTime = gameTime;
      if (!_loadingPlayers) {
        checkAllReady();
        roomScene.isFull = !getPhotoModel(-1);
        roomScene.playersAltered = true;
      }
      return;
    }

    for (let i = 0; i < playerNum; i++) {
      const item = photoModel.get(i);
      if (item && item.id === -1) {
        item.id = uid;
        item.screenName = name;
        item.general = avatar;
        item.avatar = avatar;
        item.ready = ready;
        item.sealed = false;
        item.gameTime = gameTime;

        if (!_loadingPlayers) {
          checkAllReady();
          roomScene.isFull = !getPhotoModel(-1);
          roomScene.playersAltered = true;
        }

        return;
      }
    }
  }

  function removePlayer(sender, data) {
    // jsonData: int uid
    const uid = data[0];
    const model = getPhotoModel(uid);
    if (typeof(model) !== "undefined") {
      model.id = -1;
      model.screenName = "";
      model.avatar = "";
      model.general = "";
      model.isOwner = false;
      model.ready = false;
      roomScene.isFull = false;
      roomScene.playersAltered = true;
      checkAllReady();
    }
  }

  function resetPhotos() {
    photoModel.clear();
    observerModel.clear();
    const gt = Lua.evaluate(`Self.player:getTotalGameTime()`);
    const slotCount = Math.max(10, playerNum);
    for (let i = 0; i < slotCount; i++) {
      const isSelfSeat = !roomScene.isRoomObserver && i === 0;
      photoModel.append({
        id: isSelfSeat ? Self.id : -1,
        avatar: isSelfSeat ? Self.avatar : "",
        screenName: isSelfSeat ? Self.screenName : "",
        seatNumber: i + 1,
        kingdom: "unknown",
        isOwner: false,
        ready: false,
        sealed: i >= playerNum,
        win: 0,
        run: 0,
        total: 0,
        gameTime: isSelfSeat ? gt : 0,
      });
    }

    if (roomScene.isRoomObserver) {
      // 旁观者不占座位，把自己加入旁观列表
      addObserver(null, [Self.id, Self.screenName, Self.avatar]);
    }

    if (!_loadingPlayers) {
      checkCanAddRobot();
      checkAllReady();
    }
    isFull = !getPhotoModel(-1);
  }

  function loadPlayerData(sender) {
    // 返回房间前先与 Lua.client 同步最新容量/配置，防止停留在结算页期间发生 ChangeRoom 导致座位上限过旧
    const luaClient = Lua.client;
    if (luaClient) {
      if (typeof luaClient.capacity === "number" && luaClient.capacity > 0) {
        Config.roomCapacity = luaClient.capacity;
        playerNum = luaClient.capacity;
      }
      if (typeof luaClient.timeout === "number" && luaClient.timeout > 0) {
        Config.roomTimeout = luaClient.timeout - 1;
      }
      if (luaClient.settings) {
        PackSync.setRoomSettings(luaClient.settings);
        let displayName = luaClient.settings.roomName || "";
        if (luaClient.settings.roomId !== undefined) {
          displayName += "[{id}]".replace("{id}", luaClient.settings.roomId);
        }
        if (displayName) Config.headerName = displayName;
      }
    }

    const datalist = Lua.evaluate(`table.map(ClientInstance.players, function(p)
      local cp = p.player
      local gameData = cp:getGameData()
      return {
        id = p.id,
        name = cp:getScreenName(),
        avatar = cp:getAvatar(),
        ready = p.ready,
        isOwner = p.owner,
        gameTime = cp:getTotalGameTime(),
        total = gameData:at(0),
        win = gameData:at(1),
        run = gameData:at(2),
      }
    end)`) || [];

    const obdatalist = Lua.evaluate(`table.map(ClientInstance.observers or {}, function(t)
      local cp = t[2]
      return {
        id = cp:getId(),
        name = cp:getScreenName(),
        avatar = cp:getAvatar(),
      }
    end)`) || [];

    let selfOwner = false;
    let selfReady = false;
    let shouldAutoReady = false;

    _loadingPlayers = true;
    try {
      resetPhotos();

      for (const d of datalist) {
        if (!d) continue;
        const effReady = (d.id < 0) ? true : !!d.ready;
        if (d.id === Self.id && !roomScene.isRoomObserver) {
          selfOwner = !!d.isOwner;
          selfReady = effReady;
          if (!d.isOwner && !effReady && !Config.observing) {
            shouldAutoReady = true;
          }
        } else {
          addPlayer(null, [d.id, d.name, d.avatar, effReady, d.gameTime]);
        }
        const model = getPhotoModel(d.id);
        if (!model) continue;
        model.ready = effReady;
        model.isOwner = !!d.isOwner;
        model.total = d.total;
        model.win = d.win;
        model.run = d.run;
        model.gameTime = d.gameTime;
      }

      for (const d of obdatalist) {
        if (!d) continue;
        addObserver(null, [d.id, d.name, d.avatar]);
      }

      roomScene.isFull = !getPhotoModel(-1);
      roomScene.isOwner = selfOwner;
      roomScene.isReady = selfReady;
      roominfo.refresh();
      refreshRoomMissingPacks();
      checkCanAddRobot();
      checkAllReady();
    } finally {
      _loadingPlayers = false;
    }

    if (shouldAutoReady && !roomScene.roomUnlistedCardRisk) {
      Cpp.notifyServer("Ready", "");
    }
    if (roomScene.isOwner && !roomScene.isFull && !isRoomObserver) {
      addInitComputers();
    }
    if (roomScene.isAllReady && roomScene.isOwner && !isRoomObserver
        && Cpp.quickStartMode && !roomScene.roomUnlistedCardRisk) {
      Cpp.notifyServer("StartGame", "");
    }
  }

  function restartGame(sender) {
    loadPlayerData(sender);
    if (roomScene.roomUnlistedCardRisk) {
      App.showToast(PackSync.tr("PackSyncUnlistedCardRestart"));
      return;
    }
    Cpp.notifyServer("StartGame", "");
  }

  function startGame() {
    canKickOwner = false;
    kickOwnerTimer.stop();
    if (room_drawer.opened) room_drawer.close();
    if (inviteDialog.opened) inviteDialog.close();

    const boardgame = Lua.evaluate(`(function()
      local bg = Fk:getBoardGame(ClientInstance.settings.gameMode)
      return bg and bg.name or ""
    end)()`);
    if (!boardgame) {
      App.showToast(PackSync.tr("Missing required expansion packs. Please download them and quit the game and reconnect."));
      return;
    }

    const settings = Lua.client ? Lua.client.settings : null;
    if (!Config.serverPackSyncSupported) {
      console.log("[PackSync] 开始游戏：服务器扩展包目录不可用，已跳过扩展包检查");
    } else if (settings) {
      const missing = PackSync.missingMandatoryPacks(settings.gameMode);
      if (missing.length > 0) {
        console.log("[PackSync] 开始游戏被拦截，缺少扩展包：",
                    PackSync.formatPackNamesForLog(missing));
        PackSync.promptMissingPacks({
          gameMode: settings.gameMode,
          reason: "start_game",
          packs: missing,
          hasCardIdAlignmentExtra: false,
          cardIdAlignmentPacks: [],
          cardIdAlignmentTriggerPacks: [],
        });
        Cpp.notifyServer("QuitRoom", "");
        return;
      }
      if (PackSync.hasUnlistedCardPackRisk(settings.gameMode,
            PackSync.normalizeDisabledPack(settings.disabledPack))) {
        App.showToast(PackSync.tr("PackSyncUnlistedCardRestart"));
        Cpp.notifyServer("QuitRoom", "");
        return;
      }
    }

    Backend.playSound("./audio/system/gamestart");

    let data;
    const ui_config = Config.enabledUIPackages[boardgame];
    const hasUIPackage = Lua.fn(`function(name)
      return Fk:getUIPackage(name) ~= nil
    end`);
    const getUIPackagePage = Lua.fn(`function(name)
      return Fk.ui_packages[name].page
    end`);
    if (ui_config !== undefined && ui_config !== "default" && hasUIPackage(ui_config)) {
      data = getUIPackagePage(ui_config);
    } else {
      data = Lua.evaluate(`Fk:getBoardGame(ClientInstance.settings.gameMode).page`)
    }
    App.changeRoomPage(data);
  }

  function changeRoomConfig(_, data) {
    App.setBusy(false);

    Config.roomCapacity = data[0];
    Config.roomTimeout = data[1] - 1;
    const roomSettings = data[2];
    PackSync.setRoomSettings(roomSettings);
    Config.heg = roomSettings.gameMode.includes('heg_mode');

    let displayName = roomSettings.roomName;
    if (roomSettings.roomId !== undefined) {
      displayName += "[{id}]".replace("{id}", roomSettings.roomId);
    }
    Config.headerName = displayName;

    playerNum = Config.roomCapacity;
    while (photoModel.count < playerNum) {
      photoModel.append({
        id: -1, avatar: "", screenName: "", seatNumber: photoModel.count + 1,
        kingdom: "unknown", isOwner: false, ready: false, sealed: false,
        win: 0, run: 0, total: 0, gameTime: 0,
      });
    }
    for (let i = 0; i < photoModel.count; i++) {
      photoModel.get(i).sealed = i >= playerNum;
    }
    roominfo.refresh();
    refreshRoomMissingPacks();

    checkAllReady();
    checkCanAddRobot();
    isFull = !getPhotoModel(-1);

    App.showToast(Lua.tr("$RoomConfigChanged"));
  }

  function autoAddRobot() {
    const robotNum = playerNum - 1
    if (Cpp.quickStartMode !== "") {
      for (let i = 0; i < robotNum; i++) Cpp.notifyServer("AddRobot", "");
    }
  }

  function addObserver(sender, data) {
    // data: int id, string screenName, string avatar[, ...]
    const id = data[0];
    for (let i = 0; i < observerModel.count; i++) {
      if (observerModel.get(i).id === id) return;
    }
    observerModel.append({
      id: id,
      screenName: data[1],
      avatar: data[2],
    });
  }

  function removeObserver(sender, data) {
    // data: int uid
    const uid = data[0];
    for (let i = 0; i < observerModel.count; i++) {
      if (observerModel.get(i).id === uid) {
        observerModel.remove(i);
        return;
      }
    }
  }

  function handleSwitchToPlayer(_, data) {
    // data: int uid
    const uid = data[0];
    const dat = { id: uid };
    for (let i = 0; i < observerModel.count; i++) {
      const model = observerModel.get(i);
      if (model.id === uid) {
        dat.screenName = model.screenName;
        dat.avatar = model.avatar;
        observerModel.remove(i);
        break;
      }
    }

    addPlayer(_, [dat.id, dat.screenName, dat.avatar, false]);

    if (uid === Self.id) {
      Config.observing = false;
    }
  }

  function handleSwitchToObserver(_, data) {
    // data: int uid
    const uid = data[0];
    const model = getPhotoModel(uid);
    if (typeof(model) !== "undefined") {
      addObserver(_, [model.id, model.screenName, model.avatar]);

      model.id = -1;
      model.screenName = "";
      model.avatar = "";
      model.general = "";
      model.isOwner = false;
      model.ready = false;
      roomScene.isFull = false;
      roomScene.playersAltered = true;
      checkAllReady();
    }

    if (uid === Self.id) {
      Config.observing = true;
    }
  }

  function openInviteDialog() {
    inviteDialog.sourceComponent = Qt.createComponent("InvitePlayerDialog.qml");
    inviteDialog.open();
    Cpp.notifyServer("RequestInvitePlayerList", "");
  }

  function updateInvitePlayerList(sender, jsonStr) {
    const data = JSON.parse(jsonStr);
    if (inviteDialog.status === Loader.Ready && inviteDialog.item) {
      inviteDialog.item.setData(data);
    } else {
      const retryTimer = Qt.createQmlObject('import QtQuick; Timer { interval: 50; repeat: false }', inviteDialog);
      retryTimer.triggered.connect(function() {
        if (inviteDialog.status === Loader.Ready && inviteDialog.item) {
          inviteDialog.item.setData(data);
        }
      });
      retryTimer.start();
    }
  }

  function receiveInvite(sender, jsonStr) {
    const data = JSON.parse(jsonStr);
    const comp = Qt.createComponent("InviteNotification.qml");
    if (comp.status === Component.Ready) {
      comp.createObject(inviteNotificationArea, {
        inviteId: data.inviteId,
        inviterName: data.inviterName,
        roomId: data.roomId,
        gameMode: data.gameMode,
      });
    }
  }

  function inviteResult(sender, jsonStr) {
    const data = JSON.parse(jsonStr);
    const result = data.result;
    let msg = "";
    switch (result) {
      case "accepted": msg = Lua.tr("Invite accepted"); break;
      case "rejected": msg = Lua.tr("Invite rejected"); break;
      case "expired": msg = Lua.tr("Invite expired"); break;
      case "offline": msg = Lua.tr("Player offline"); break;
      case "full_or_started": msg = Lua.tr("Room is full or game started"); break;
      case "already_in_room": msg = Lua.tr("Player already in room"); break;
      case "cooldown": msg = Lua.tr("Please wait before inviting again"); break;
      default: msg = Lua.tr("Invite failed");
    }
    App.showToast(msg);
  }

  Component.onCompleted: {
    addCallback(Command.UpdateGameData, updateGameData);
    addCallback(Command.RoomOwner, setRoomOwner);

    addCallback(Command.ReadyChanged, readyChanged);
    addCallback(Command.AddPlayer, addPlayer);
    addCallback(Command.RemovePlayer, removePlayer);

    addCallback(Command.StartGame, startGame);
    addCallback(Command.BackToRoom, loadPlayerData);
    addCallback(Command.RestartGame, restartGame);

    addCallback(Command.ChangeRoom, changeRoomConfig);

    addCallback("AddObserver", addObserver);
    addCallback("RemoveObserver", removeObserver);
    addCallback("SwitchToPlayer", handleSwitchToPlayer);
    addCallback("SwitchToObserver", handleSwitchToObserver);

    addCallback("InvitePlayerList", updateInvitePlayerList);
    addCallback("ReceiveInvite", receiveInvite);
    addCallback("InviteResult", inviteResult);

    playerNum = Config.roomCapacity;
    canChangeRoom = Config.serverFeatures.includes("ChangeRoom");
    resetPhotos();
    autoAddRobot();
    refreshRoomMissingPacks();

    if (roomScene.isRoomObserver) {
      App.showToast(Lua.tr("$EnterRoomObserve"));
      // 旁观开局前进入：从 EnterRoom 数据恢复已有玩家列表（须在 resetPhotos 之后）
      const playerList = Lua.client.settings._players;
      if (playerList) {
        for (const p of playerList) {
          addPlayer(null, [p[0], p[1], p[2], !!p[3], p[4]]);
          if (p[5]) setRoomOwner(null, [p[0]]);
        }
      }
      // 同步已有旁观者列表（含自己，addObserver 内部去重）
      const observerList = Lua.client.settings._observers;
      if (observerList) {
        for (const o of observerList) {
          addObserver(null, [o[0], o[1], o[2]]);
        }
      }
    } else {
      App.showToast(Lua.tr("$EnterRoom"));
    }
  }
}
