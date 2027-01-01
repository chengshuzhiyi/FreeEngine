// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Window
import QtQuick.Layouts

import Fk
import Fk.Components.Lobby
import Fk.Components.Common
import Fk.Widgets as W
import Fk.Components.Settings as S

W.PageBase {
  id: root
  property alias roomModel: roomModel
  property var roomInfoCache: ({})

  component UpdateDot: Rectangle {
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 3
    width: 11; height: 11; radius: 6
    color: "#e5484d"
    border.color: "white"
    z: 2
  }

  property string password

  property int lobbyPlayerNum: 0
  property int serverPlayerNum: 0

  readonly property bool hasProfiles: !Config.consoleStartRequested &&
      Config.serverFeatures.includes("ProfileStats") && Config.serverFeatures.includes("PlayerHomes")
  readonly property real sideWidth: Math.max(212, Math.min(350, root.width * 0.245))
  readonly property int edgeGap: root.width < 1020 ? 12 : 22
  property int viewedPlayer: 0

  function openHome(playerId) {
    if (homePopup.visible) return
    root.viewedPlayer = playerId
    homePopup.open()
  }

  property bool filtering: false // 筛选状态，用于刷新房间按钮

  ListModel {
    id: roomModel
  }

  // Keep the user's custom lobby picture. Only the built-in backdrop follows the style.
  S.Scene {
    anchors.fill: parent
    showArt: Config.lobbyBg === Cpp.path + "/image/background" && S.Theme.current.key !== "jade"
    spread: 1
    animate: !homePopup.visible && !lobby_drawer.visible && mainStack.currentItem === root
    Rectangle {
      anchors.fill: parent
      visible: parent.showArt
      color: Qt.alpha(S.Theme.base, 0.25)
    }
  }

  Component {
    id: styleSettings
    EditProfile { currentIndex: 4 }
  }

  Timer {
    id: opTimer
    interval: 1000
  }

  ColumnLayout {
    id: roomListLayout
    anchors.top: parent.top
    anchors.bottom: buttonRow.top
    anchors.left: parent.left
    anchors.right: serverInfoLayout.left
    anchors.margins: root.edgeGap
    spacing: 14
    clip: true

    Rectangle {
      Layout.fillWidth: true
      implicitHeight: 58
      color: S.Theme.paper
      radius: S.Theme.radius
      RowLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 7
        AbstractButton {
          id: identity
          objectName: "lobbySettings"
          Layout.preferredWidth: parent.width >= 770 ? 170 : parent.width >= 570 ? 132 : 40
          implicitHeight: 40
          hoverEnabled: true
          Accessible.name: Lua.tr("Player settings")
          ToolTip.visible: hovered
          ToolTip.text: Lua.tr("Player settings")
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          contentItem: RowLayout {
            spacing: 9
            Avatar {
              Layout.preferredWidth: 38
              Layout.preferredHeight: 38
              general: Cpp.self.avatar
            }
            ColumnLayout {
              visible: identity.width > 50
              spacing: 1
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: Config.hideScreenName ? Lua.tr("Player") : Cpp.self.screenName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: 15
                font.weight: Font.DemiBold
                color: identity.hovered ? S.Theme.jade : S.Theme.ink
              }
              Text {
                Layout.fillWidth: true
                text: !Config.hideAllTitles && Config.myTitle ? Config.myTitle : Lua.tr("Player settings")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: 12
                color: S.Theme.muted
              }
            }
          }
          onClicked: {
            lobby_drawer.sourceComponent = Qt.createComponent("Fk.Pages.Lobby", "EditProfile")
            lobby_drawer.open()
          }
        }
        AbstractButton {
          id: autoFilterRoomCheck
          objectName: "autoFilter"
          checkable: true
          checked: true
          hoverEnabled: true
          Layout.fillWidth: true
          Layout.minimumWidth: 24
          text: parent.width >= 780 ? Lua.tr("Automatically Filter Room List") : Lua.tr("Auto filter")
          ToolTip.visible: hovered
          ToolTip.text: Lua.tr("Automatically Filter Room List")
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          contentItem: RowLayout {
            spacing: 7
            Rectangle {
              implicitWidth: 16
              implicitHeight: 16
              radius: 4
              border.color: S.Theme.jade
              color: autoFilterRoomCheck.checked ? S.Theme.jade : S.Theme.panel
              S.Icon { anchors.centerIn: parent; size: 13; name: "check"; color: S.Theme.onAccent; visible: autoFilterRoomCheck.checked }
            }
            Text {
              text: autoFilterRoomCheck.text
              Layout.fillWidth: true
              color: S.Theme.ink
              font.pixelSize: 13
              elide: Text.ElideRight
            }
          }
        }
        S.Button {
          id: exitButton
          objectName: "exitLobby"
          symbol: "back"
          text: Lua.tr("Exit Lobby")
          onClicked: {
            App.showToast("Goodbye.")
            Config.saveConf()
            Cpp.quitLobby()
            App.backToStart()
          }
        }
        S.Button {
          symbol: "reset"
          text: parent.width >= 505 ? Lua.tr("Refresh Room List").arg(roomModel.count) : String(roomModel.count)
          hint: Lua.tr("Refresh Room List").arg(roomModel.count)
          enabled: !opTimer.running
          onClicked: {
            opTimer.start()
            root.filtering = autoFilterRoomCheck.checked
            Cpp.notifyServer("RefreshRoomList", "")
          }
        }
        S.Button {
          text: Lua.tr("Filter")
          onClicked: {
            lobby_drawer.sourceComponent = Qt.createComponent("FilterRoom.qml")
            lobby_drawer.open()
          }
        }
        S.Button {
          primary: true
          text: Lua.tr("Create Room")
          onClicked: {
            lobby_drawer.sourceComponent = Qt.createComponent("CreateRoom.qml")
            lobby_drawer.open()
            Config.observing = false
            Config.replaying = false
          }
        }
      }
    }

    GridView {
      id: roomList
      cellWidth: Math.max(1, Math.floor(width / Math.max(1, Math.floor(width / 276))))
      cellHeight: 114
      Layout.fillHeight: true
      Layout.fillWidth: true
      ScrollBar.vertical: ScrollBar {}
      delegate: RoomDelegate {
        width: Math.max(0, roomList.cellWidth - 8)
        onJoin: (id, count, limit, pw) => root.enterRoom(id, count, limit, pw)
        onWatch: (id, pw) => root.observeRoomOnly(id, pw)
        timer: opTimer
      }
      clip: true
      model: roomModel
    }
  }

  Rectangle {
    id: serverInfoLayout
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: buttonRow.top
    anchors.margins: root.edgeGap
    width: root.sideWidth
    color: S.Theme.paper
    radius: S.Theme.radius
    property int section: 1
    property int unread: 0
    onSectionChanged: if (section === 2) unread = 0

    RowLayout {
      id: tabs
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 9
      spacing: 4
      Repeater {
        model: ["Online", "Announcements", "Lobby chat"]
        delegate: S.Button {
          required property string modelData
          required property int index
          objectName: "lobbyTab_" + index
          Layout.fillWidth: true
          Layout.preferredWidth: 75
          Layout.minimumWidth: 0
          compact: true
          horizontalPadding: 3
          visible: index !== 0 || root.hasProfiles
          text: Lua.tr(modelData) + (index === 2 && serverInfoLayout.unread ? " · " + Math.min(serverInfoLayout.unread, 99) : "")
          primary: serverInfoLayout.section === index
          flat: !primary
          onClicked: serverInfoLayout.section = index
        }
      }
    }
    StackLayout {
      anchors.top: tabs.bottom
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: 10
      id: lobbySections
      currentIndex: serverInfoLayout.section
      onCurrentIndexChanged: if (changeSection) changeSection.play()
      S.Reveal { id: changeSection; view: lobbySections }
      OnlinePlayers {
        supported: root.hasProfiles
        foreground: root.visible && !homePopup.visible && !lobby_drawer.visible && mainStack.currentItem === root
        onOpenProfile: playerId => root.openHome(playerId)
      }
      Flickable {
        ScrollBar.vertical: ScrollBar {}
        flickableDirection: Flickable.VerticalFlick
        contentHeight: bulletin_info.height
        clip: true
        Text {
          id: bulletin_info
          width: parent.width - 6
          wrapMode: Text.WordWrap
          color: S.Theme.ink
          linkColor: S.Theme.jade
          textFormat: Text.MarkdownText
          text: Config.serverMotd + "\n\n___\n\n" + Lua.tr("Bulletin Info")
          onLinkActivated: link => App.openWeb(link)
        }
      }
      ChatBox {
        id: lobbyChat
        isLobby: true
        textColor: S.Theme.ink
        highlightColor: S.Theme.wash
        color: S.Theme.panel
        clip: true
      }
    }
  }

  W.PopupLoader {
    id: homePopup
    objectName: "playerHomePopup"
    anchors.centerIn: parent
    padding: 0
    modal: true
    width: Config.winWidth * 0.86
    height: Config.winHeight * 0.9
    sourceComponent: visible ? homeContent : null
  }
  Component {
    id: homeContent
    Rectangle {
      id: frame
      signal finish()
      color: S.Theme.paper
      property bool switching: false
      PlayerHome {
        anchors.fill: parent
        visible: !frame.switching
        stats: homeStats
        onSwitchMode: frame.switching = true
        onFinish: frame.finish()
      }
      ModeStatistics {
        id: homeStats
        objectName: "publicStats"
        playerId: root.viewedPlayer
        visible: frame.switching
        anchors.fill: parent
        anchors.topMargin: 16
        onFinished: frame.switching = false
      }
    }
  }

  component PageButton: S.Button {
    required property var model
    readonly property string thumbnailUrl: model.iconUrl || ""
    text: Lua.tr(model.name)
    horizontalPadding: 12
    implicitHeight: 40
    textSize: 15
    icon.source: thumbnailUrl
    icon.color: thumbnailUrl.startsWith(Cpp.path + "/image/symbolic/") ? foreground : "transparent"
    iconSize: 24
    symbol: "box"
    UpdateDot { visible: model.name === "Generals Overview" && Config.hasGeneralUpdates }
  }

  Rectangle {
    id: buttonRow
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 56
    color: S.Theme.paper
    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: root.edgeGap
      anchors.rightMargin: root.edgeGap
      spacing: 8
      ColumnLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 1
        Text {
          Layout.fillWidth: true
          text: Lua.tr("$OnlineInfo").arg(root.lobbyPlayerNum).arg(root.serverPlayerNum)
          font.pixelSize: 14
          font.weight: Font.DemiBold
          color: S.Theme.ink
          elide: Text.ElideRight
        }
        Text {
          Layout.fillWidth: true
          text: "Powered by FreeKill " + Cpp.version
          font.pixelSize: 11
          color: S.Theme.muted
          elide: Text.ElideRight
        }
      }
      Repeater {
        model: ListModel { id: preferredButtonsModel }
        delegate: PageButton {
          objectName: "shortcut_" + model.name
          Layout.maximumWidth: Math.max(64, (root.width - 438) / Math.max(1, preferredButtonsModel.count))
          onClicked: root.handleClickButton(model)
        }
      }
      S.Button {
        objectName: "lobbyStyle"
        symbol: "palette"
        hint: Lua.tr("Interface style")
        implicitHeight: 40
        onClicked: {
          lobby_drawer.sourceComponent = styleSettings
          lobby_drawer.open()
        }
      }
      S.Button {
        objectName: "morePages"
        icon.source: Cpp.path + "/image/symbolic/categories/emoji-symbols-symbolic.svg"
        icon.color: foreground
        symbol: "grid"
        implicitHeight: 40
        text: Lua.tr("More pages")
        UpdateDot {
          visible: Config.hasGeneralUpdates && !Config.preferredButtons.includes("Generals Overview")
        }
        onClicked: morePagesDrawer.open()
      }
    }
  }

  Drawer {
    id: morePagesDrawer
    width: 0.6 * Config.winWidth
    height: Config.winHeight
    interactive: mainStack.currentItem === root
    edge: Qt.RightEdge

    dim: false

    background: Rectangle {
      color: S.Theme.paper
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.2; color: S.Theme.paper }
      }
    }

    Item {
      // 经典Popup要套壳个Item 烂QML
      id: moreManager
      property bool isManageMode: false

      width: parent.width / Config.winScale
      height: parent.height / Config.winScale
      scale: Config.winScale
      anchors.centerIn: parent

      ColumnLayout {
        height: parent.height - 20
        width: parent.width * 0.8 - 80//- 40 - 40
        anchors.right: parent.right
        anchors.rightMargin: 40

        ListView {
          id: morePagesListView
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true

          spacing: 16

          model: ListModel {
            id: morePagesModel
          }

          delegate: ColumnLayout {
            id: morePagesItem
            width: morePagesListView.width

            Text {
              text: Lua.tr(pkname)
              color: S.Theme.ink
              font.pixelSize: 18
              // font.bold: true
              textFormat: Text.RichText
              wrapMode: Text.WrapAnywhere
              Layout.fillWidth: true
            }

            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: 2
              color: S.Theme.rule
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.4; color: S.Theme.outline }
                GradientStop { position: 0.6; color: "transparent" }
              }
            }

            Item {
              Layout.preferredHeight: 4
            }

            Grid {
              rowSpacing: 8
              columnSpacing: 8
              columns: 3
              Layout.leftMargin: 2

              Repeater {
                model: pages
                delegate: PageButton {
                  objectName: "page_" + model.name
                  primary: moreManager.isManageMode && Config.preferredButtons.includes(model.name)
                  width: morePagesItem.width / 3 - 8

                  onClicked: {
                    if (moreManager.isManageMode) {
                      const idx = Config.preferredButtons.indexOf(model.name);
                      if (idx !== -1) {
                        Config.preferredButtons.splice(idx, 1);
                      } else {
                        Config.preferredButtons.unshift(model.name);
                        if (Config.preferredButtons.length > 5) {
                          Config.preferredButtons.pop();
                        }
                      }
                      Config.saveConf();
                      root.rearrangePreferred();
                    } else {
                      morePagesDrawer.close();
                      root.handleClickButton(model);
                    }
                  }

                }
              }
            }
          }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 2
          color: S.Theme.rule
          gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.4; color: "transparent" }
            GradientStop { position: 0.6; color: S.Theme.outline }
          }
        }

        Item {
          Layout.preferredHeight: 4
        }

        S.Button {
          Layout.alignment: Qt.AlignRight
          Layout.preferredWidth: parent.width / 3 - 4
          objectName: "manageShortcuts"
          text: moreManager.isManageMode ? "完成修改" : "添加到下方"
          primary: moreManager.isManageMode
          onClicked: {
            moreManager.isManageMode = !moreManager.isManageMode;
          }
        }
      }
    }
  }

  ColumnLayout {
    id: inviteNotificationArea
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: 100
    anchors.rightMargin: 20
    spacing: 12
    width: 280
    z: 999
  }

  MessageDialog {
    id: packTipDialog
    title: ""
    informativeText: PackSync.tr("LobbyMissingPacksTip")
    buttons: MessageDialog.Ok
    onButtonClicked: packTipDialog.close()
  }

  W.PopupLoader {
    id: lobby_drawer
    padding: 0
    width: Config.winWidth * 0.80
    height: Config.winHeight * 0.95
    anchors.centerIn: parent
  }

  function enterRoom(roomId, playerNum, capacity, pw) {
    Config.replaying = false;
    PackSync.rememberRoomAttempt(roomId, pw);
    if (playerNum < capacity) {
      Config.observing = false;
      App.setBusy(true);
      Cpp.notifyServer("EnterRoom", [roomId, pw]);
    } else {
      Config.observing = true;
      App.setBusy(true);
      Cpp.notifyServer("ObserveRoom", [roomId, pw]);
    }
  }

  function observeRoomOnly(roomId, pw) {
    Config.replaying = false;
    Config.observing = true;
    PackSync.rememberRoomAttempt(roomId, pw);
    App.setBusy(true);
    Cpp.notifyServer("ObserveRoom", [roomId, pw]);
  }

  Danmu {
    id: danmu
    width: parent.width
  }

  function addToChat(pid, raw: var, msg: var) {
    if (raw.type !== 1) return;
    msg = msg.replace(/\{emoji([0-9]+)\}/g,
      `<img src="${Cpp.path}/image/emoji/$1.png" height="24" width="24" />`);
    raw.msg = raw.msg.replace(/\{emoji([0-9]+)\}/g,
      `<img src="${Cpp.path}/image/emoji/$1.png" height="24" width="24" />`);
    lobbyChat.append(msg);
    if (serverInfoLayout.section !== 2) serverInfoLayout.unread++;
    danmu.sendLog("<b>" + raw.userName + "</b>: " + raw.msg);
  }

  function sendDanmu(msg) {
    danmu.sendLog(msg);
    lobbyChat.append(msg);
  }

  function updateRoomList(sender, data: var) {
    roomModel.clear();
    data.forEach(room => {
      const [roomId, roomName, gameMode, playerNum, capacity, hasPassword,
        outdated, watchable] = room;
      // 第9个字段：-1 未下发 / 0 等待中 / 1 已开局
      const started = room.length > 8 ? (room[8] === true ? 1 : 0) : -1;
      if (filtering) { // 筛选
        const f = Config.preferredFilter;
        if ((f.name !== '' && !roomName.includes(f.name))
          || (f.id !== '' && !roomId.toString().includes(f.id))
          || (f.modes.length > 0 && !f.modes.includes(PackSync.resolveGameModeName(gameMode)))
          || (f.full !== 2 &&
            (f.full === 0 ? playerNum < capacity : playerNum >= capacity))
          || (f.hasPassword !== 2 &&
            (f.hasPassword === 0 ? !hasPassword : hasPassword))
          // || (capacityList.length > 0 && !capacityList.includes(capacity))
        ) return;
      }
      roomModel.append({
        roomId, roomName, gameMode, playerNum, capacity,
        hasPassword, outdated, watchable: !!watchable, started,
      });
    });
    filtering = false;
  }

  function updatePlayerNum(sender, data) {
    const l = data[0];
    const s = data[1];
    lobbyPlayerNum = l;
    serverPlayerNum = s;
  }

  function handleEnterRoom(sender, data) {
    homePopup.close();
    // jsonData: int capacity, int timeout, settings
    Config.roomCapacity = data[0];
    Config.roomTimeout = data[1] - 1;
    const roomSettings = data[2];
    PackSync.setRoomSettings(roomSettings);
    Config.heg = String(roomSettings.gameMode || "").includes('heg_mode');

    let displayName = roomSettings.roomName;
    if (roomSettings.roomId !== undefined) {
      displayName += "[{id}]".replace("{id}", roomSettings.roomId);
    }
    Config.headerName = displayName;
    Config.observing = !!roomSettings.isObserver;
    App.enterNewPage(Qt.createComponent("Fk.Pages.Common", "RoomPage"), {
      replaySession: Config.replaying,
      gameComponent: Qt.createComponent("Fk.Pages.Common", "WaitingRoom"),
    });
    App.setBusy(false);
  }

  Timer {
    id: quickAddRobotTimer
    interval: 500
    repeat: false
    onTriggered: {
      const num = Lua.call("GetCompNum") ?? {};
      const cur = num.curComp ?? 0;
      const needRobots = Math.max(1, num.minComp ?? 0) - cur;
      if (needRobots > 0) {
        for (let i = 0; i < needRobots; i++) {
          Cpp.notifyServer("AddRobot", "");
        }
      }
    }
  }
  function receiveInvite(sender, jsonStr) {
    const data = JSON.parse(jsonStr);
    const comp = Qt.createComponent("../Common/InviteNotification.qml");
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
    let msg = "";
    switch (data.result) {
      case "accepted": msg = Lua.tr("Invite accepted"); break;
      case "rejected": msg = Lua.tr("Invite rejected"); break;
      case "offline": msg = Lua.tr("Player offline"); break;
      case "full_or_started": msg = Lua.tr("Room is full or game started"); break;
      case "already_in_room": msg = Lua.tr("Player already in room"); break;
      case "cooldown": msg = Lua.tr("Please wait before inviting again"); break;
      case "expired": msg = Lua.tr("Invite expired"); break;
      default: msg = Lua.tr("Invite failed");
    }
    App.showToast(msg);
  }

  function handleClickButton(data) {
    const { popup, qml } = data;
    const comp = Lua.createComponent(qml);
    if (!popup) {
      App.enterNewPage(comp);
    } else {
      lobby_drawer.sourceComponent = comp;
      lobby_drawer.open();
    }
  }

  function rearrangePreferred(){
    const preferredOrder = [];
    preferredButtonsModel.clear();
    for (let i = 0; i < morePagesModel.count; i++) {
      const v = morePagesModel.get(i);
      for (let j = 0; j < v.pages.count; j++) {
        const vp = v.pages.get(j);
        const vi = Config.preferredButtons.indexOf(vp.name)
        if (vi !== -1) {
          preferredOrder[vi] = vp;
        }
      }
    }
    for (let i = 0; i < preferredOrder.length; i++) {
      const vp = preferredOrder[i];
      if (vp !== undefined)
      preferredButtonsModel.append(vp);
    }
  }

  Component.onCompleted: {
    Lua.client = Lua.createProxy("ClientInstance");
    Lua.selfPlayer = Lua.createProxy("Self");
    Lua.fk = Lua.createProxy("Fk");

    addCallback(Command.UpdateRoomList, updateRoomList);
    addCallback(Command.UpdatePlayerNum, updatePlayerNum);

    addCallback(Command.EnterRoom, handleEnterRoom);
    addCallback("ReceiveInvite", receiveInvite);
    addCallback("InviteResult", inviteResult);

    const customPagesSpecs = Lua.fn(`function()
      local pkgs = table.map(table.filter(Fk.package_names, function(name)
        return Fk.packages[name].customPages ~= nil
      end), function(name)
        return {
          name = name,
          pages = Fk.packages[name].customPages
        }
      end)

      return pkgs
    end`)();

    customPagesSpecs.unshift({
      name: "default",
      pages: [
        {
          name: "Modes Overview",
          iconUrl: Cpp.path + "/image/symbolic/categories/applications-games-symbolic.svg",
          qml: {
            uri: "Fk.Pages.Common",
            name: "ModesOverview",
          }
        },
        {
          name: "Replay",
          iconUrl: Cpp.path + "/image/symbolic/categories/emoji-recent-symbolic.svg",
          qml: {
            uri: "Fk.Pages.Replay",
            name: "Replay",
          }
        },
        {
          name: "Settings",
          iconUrl: Cpp.path + "/image/symbolic/categories/applications-system-symbolic.svg",
          popup: true,
          qml: {
            uri: "Fk.Pages.Lobby",
            name: "EditProfile",
          }
        },
        {
          name: "称号图鉴",
          iconUrl: Cpp.path + "/image/symbolic/places/user-bookmarks-symbolic.svg",
          popup: true,
          qml: {
            uri: "Fk.Pages.Lobby",
            name: "TitleGalleryPage",
          }
        },
        {
          name: "About",
          iconUrl: Cpp.path + "/image/symbolic/actions/help-about-symbolic.svg",
          qml: {
            uri: "Fk.Pages.Common",
            name: "About",
          }
        },
      ],
    })

    // 标准包旧版引用了远程图标，优先使用客户端自带的图案。
    const standardIcons = {
      "Generals Overview": "symbolic/status/avatar-default-symbolic.svg",
      "Cards Overview": "symbolic/actions/view-paged-symbolic.svg",
      "Ban List": "symbolic/mimetypes/x-office-document-symbolic.svg",
      "Skin Settings": "symbolic/mimetypes/image-x-generic-symbolic.svg",
    }
    // 旧扩展的 iconUrl 相对于 freekill-core/Fk/Widgets，向上三级是 packages。
    const legacyPackageRoot = "../../../"
    for (const v of customPagesSpecs) {
      for (const page of v.pages) {
        let url = page.iconUrl || ""
        if (v.name === "standard" && standardIcons[page.name] && (!url || /^https?:\/\/[^/]+\/symbolic\//.test(url)))
          url = Cpp.path + "/image/" + standardIcons[page.name]
        else if (url.startsWith(legacyPackageRoot))
          url = Cpp.path + "/packages/" + url.slice(legacyPackageRoot.length)
        else if (/^(\.\/)?(packages|image)\//.test(url))
          url = Cpp.path + "/" + url.replace(/^\.\//, "")
        const localFile = url.startsWith(Cpp.path + "/") && /\.[a-z0-9]+$/i.test(url)
        page.iconUrl = localFile && !Fs.existsFile(url) ? "" : url
      }
      morePagesModel.append({
        pkname: v.name,
        pages: v.pages,
      });
    }
    rearrangePreferred();

    Db.tryInitModeSettings();

    Config.observing = false;
    Config.replaying = false;
    if (PackSync.justReconnected) {
      PackSync.justReconnected = false;
      App.showToast(PackSync.tr("PackSyncAppliedToast"));
    } else {
      App.showToast(Lua.tr("$WelcomeToLobby"));
    }

    // 首次进入大厅时提示缺少服务器扩展包如何下载
    if (!Config.lobbyPackTipShown && PackSync.missingServerPacks().length > 0) {
      Config.lobbyPackTipShown = true;
      Config.saveConf();
      packTipDialog.open();
    }
  }
}
