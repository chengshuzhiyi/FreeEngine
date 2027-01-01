import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import Fk
import Fk.Components.Common
import Fk.Widgets as W
import Fk.Components.GameCommon as GameCommon
import Fk.Pages.Common as Common
import "Logic.js" as Logic

W.PageBase {
  id: root

  property list<string> tipList: []

  property bool busy: false
  property string busyText: ""
  property bool closing: false

  property var sheduledDownload

  signal confLoaded

  onBusyChanged: busyText = "";

  GameCommon.BackgroundMedia {
    source: Config.lobbyBg
    fallbackSource: Cpp.path + "/image/background"
    anchors.fill: parent
    onFailed: App.showToast("大厅背景无法播放，已显示默认背景")
  }

  Connections {
    target: Backend
    ignoreUnknownSignals: true
    function onBackgroundSelectionCanceled() {
      Config.importingBackground = false;
    }
    function onBackgroundImported(key, url, error) {
      Config.importingBackground = false;
      if (!url || (key !== "lobbyBg" && key !== "roomBg")) {
        App.showToast(error ? ("背景导入失败：" + error) : "背景导入失败，请检查文件格式和存储空间");
        return;
      }
      Config[key] = url;
      Config.saveConf();
    }
  }

  FontLoader {
    id: fontLibian
    source: Cpp.path + "/fonts/FZLBGBK.ttf"
  }

  FontLoader {
    id: fontLi2
    source: Cpp.path + "/fonts/FZLE.ttf"
  }

  FontLoader {
    id: fontLiSu
    source: Cpp.path + "/fonts/simli.ttf"
  }

  StackView {
    id: mainStack
    visible: !root.busy
    anchors.fill: parent
  }

  BusyIndicator {
    id: busyIndicator
    running: visible
    anchors.centerIn: parent
    visible: root.busy === true
  }

  Text {
    anchors.top: busyIndicator.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.topMargin: 8
    visible: root.busy === true

    property int idx: 1
    text: root.tipList[idx - 1] ?? ""
    color: "#F0E5DA"
    font.pixelSize: 20
    font.family: Config.libianName
    style: Text.Outline
    styleColor: "#3D2D1C"
    textFormat: Text.RichText
    width: parent.width * 0.7
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WrapAnywhere

    onVisibleChanged: idx = 0;

    Timer {
      running: parent.visible
      interval: 3600
      repeat: true
      onTriggered: {
        if (root.tipList.length <= 1) return;
        const oldIdx = parent.idx;
        while (parent.idx === oldIdx) {
          parent.idx = Math.floor(Math.random() * root.tipList.length) + 1;
        }
      }
    }
  }

  Item {
    visible: root.busy === true && root.busyText !== ""
    anchors.bottom: parent.bottom
    height: 32
    width: parent.width
    Rectangle {
      anchors.fill: parent
      color: "#88EEEEEE"
    }
    Text {
      anchors.centerIn: parent
      text: root.busyText
      font.pixelSize: 24
    }
  }

  Popup {
    id: errDialog
    property var messages: []
    property string txt: messages.join("\n\n--------------------\n\n")
    modal: true
    anchors.centerIn: parent
    width: Math.min(Math.max(errText.implicitWidth + 32, 320), Config.winWidth * 0.9)
    height: Math.min(Math.max(errText.implicitHeight + 80, 140), Config.winHeight * 0.9)
    closePolicy: Popup.NoAutoClose
    padding: 12
    onClosed: messages = []
    contentItem: Item {
      Flickable {
        id: errFlick
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: errCloseBtn.top
        anchors.bottomMargin: 8
        contentWidth: width
        contentHeight: errText.implicitHeight
        clip: true

        Text {
          id: errText
          width: errFlick.width
          text: errDialog.txt
          wrapMode: Text.WordWrap
        }
      }

      W.ButtonContent {
        id: errCloseBtn
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        text: qsTr("Close")
        onClicked: errDialog.close()
      }
    }
  }

  Popup {
    id: missingPackDialog
    parent: Overlay.overlay
    property var packs: []
    property string reason: ""
    property string gameMode: ""
    property int roomId: 0
    property bool hasCardIdAlignmentExtra: false
    property var cardIdAlignmentPacks: []
    property var cardIdAlignmentTriggerPacks: []
    readonly property string reasonDescription: {
      const mode = missingPackDialog.gameMode || "";
      const modeLabel = PackSync.resolveGameModeName(mode) || mode;
      switch (missingPackDialog.reason) {
        case "start_game":
          return PackSync.tr("PackSyncStartMissingDesc").arg(modeLabel);
        case "observe":
        case "observe_waiting":
          return PackSync.tr("PackSyncObserveMissingDesc").arg(modeLabel);
        case "observe_sync":
          return PackSync.tr("PackSyncObserveSyncDesc").arg(modeLabel);
        case "room_changed":
          return PackSync.tr("PackSyncRoomChangedDesc").arg(modeLabel);
        case "create_room":
          return PackSync.tr("PackSyncCreateMissingDesc").arg(modeLabel);
        case "select_mode":
          return PackSync.tr("PackSyncModeMissingDesc").arg(modeLabel);
        default:
          return PackSync.tr("PackSyncReadyMissingDesc").arg(modeLabel);
      }
    }
    readonly property string alignPackNames: {
      const list = missingPackDialog.cardIdAlignmentPacks || [];
      const names = [];
      for (let i = 0; i < list.length; i++) {
        const e = list[i];
        const title = PackSync.localizedLabel(e) || (e && e.name) || "";
        if (title) names.push(title);
      }
      return names.join("、");
    }
    readonly property string triggerPackNames: {
      const list = missingPackDialog.cardIdAlignmentTriggerPacks || [];
      const names = [];
      for (let i = 0; i < list.length; i++) {
        const e = list[i];
        const title = PackSync.localizedLabel(e) || (e && e.name) || "";
        if (title) names.push(title);
      }
      return names.join("、");
    }
    readonly property bool isCardPrereqMissing: (missingPackDialog.cardIdAlignmentPacks || []).length > 0
    readonly property bool allReadyOnDisk: {
      const _rev = PackSync.revision;
      if (!packs || packs.length === 0) return false;
      const map = PackSync.installedMap();
      for (let i = 0; i < packs.length; i++) {
        if (PackSync.packStatus(packs[i], map) !== "ready") return false;
      }
      return true;
    }

    // 与 W.PopupLoader 一致的 Config.winScale 等比缩放，确保桌面端与安卓端尺寸统一、按钮绝不被挤出或裁切
    readonly property real uiScale: Config.winScale > 0 ? Config.winScale : 1
    readonly property real logicalW: Math.min(620, Math.max(440, (Config.winWidth / uiScale) * 0.86))
    readonly property real logicalH: Math.min(460, Math.max(300, (Config.winHeight / uiScale) * 0.84))

    modal: true
    anchors.centerIn: parent
    width: logicalW * uiScale
    height: logicalH * uiScale
    padding: 0
    clip: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
      color: "#FAFAFB"
      radius: 10 * missingPackDialog.uiScale
      border.color: "#D4D4DC"
      border.width: Math.max(1, missingPackDialog.uiScale)
    }

    Item {
      anchors.centerIn: parent
      width: parent.width / missingPackDialog.uiScale
      height: parent.height / missingPackDialog.uiScale
      scale: missingPackDialog.uiScale
      clip: true

      ColumnLayout {
          id: missingPackColumn
          anchors.fill: parent
          anchors.margins: 16
          spacing: 10

          RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
              Layout.fillWidth: true
              text: missingPackDialog.isCardPrereqMissing
                ? PackSync.tr("PackSyncCardPrereqMissingTitle")
                : (missingPackDialog.reason === "observe_sync"
                  ? PackSync.tr("PackSyncRoomSyncTitle")
                  : PackSync.tr("PackSyncRoomMissingTitle"))
              font.pixelSize: 16
              font.bold: true
              color: "#1D1D1F"
              wrapMode: Text.WordWrap
            }

            Rectangle {
              Layout.preferredWidth: 30
              Layout.preferredHeight: 30
              Layout.minimumWidth: 30
              Layout.minimumHeight: 30
              radius: 15
              color: closeMissingHover.hovered ? "#EAEAEF" : "transparent"

              Text {
                anchors.centerIn: parent
                text: "×"
                font.pixelSize: 20
                color: "#52525B"
              }

              HoverHandler {
                id: closeMissingHover
                cursorShape: Qt.PointingHandCursor
              }
              MouseArea {
                anchors.fill: parent
                onClicked: missingPackDialog.close()
              }
            }
          }

          Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            font.pixelSize: 13
            color: "#3F3F46"
            text: missingPackDialog.isCardPrereqMissing
              ? (missingPackDialog.triggerPackNames !== ""
                ? PackSync.tr("PackSyncCardPrereqMissingDesc")
                    .arg(missingPackDialog.triggerPackNames)
                    .arg(missingPackDialog.alignPackNames)
                : PackSync.tr("PackSyncCardIdConflictDesc"))
              : missingPackDialog.reasonDescription
          }

          Text {
            visible: missingPackDialog.isCardPrereqMissing
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            color: "#B45309"
            text: missingPackDialog.reasonDescription
          }

          ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 90
            clip: true
            spacing: 6
            model: missingPackDialog.packs
            ScrollBar.vertical: W.CommonScrollBar {}

            delegate: Rectangle {
              required property var modelData
              readonly property string st: {
                const _rev = PackSync.revision;
                return PackSync.effectiveStatus(modelData);
              }
              readonly property string titleText: PackSync.localizedLabel(modelData)
              readonly property string summaryText: PackSync.formatContentSummary(modelData, false)

              width: ListView.view.width - 10
              implicitHeight: itemCol.implicitHeight + 14
              radius: 7
              color: "#FFFFFF"
              border.color: "#E4E4E8"
              border.width: 1

              ColumnLayout {
                id: itemCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 9
                spacing: 4

                RowLayout {
                  Layout.fillWidth: true
                  spacing: 8

                  Text {
                    Layout.fillWidth: true
                    text: titleText + (titleText !== modelData.name ? " (" + modelData.name + ")" : "")
                    font.pixelSize: 13
                    font.bold: true
                    color: "#1D1D1F"
                    elide: Text.ElideRight
                  }

                  Rectangle {
                    Layout.preferredHeight: 20
                    Layout.preferredWidth: pBadge.implicitWidth + 12
                    Layout.minimumWidth: pBadge.implicitWidth + 12
                    radius: 10
                    color: PackSync.statusColor(st)

                    Text {
                      id: pBadge
                      anchors.centerIn: parent
                      text: PackSync.statusLabel(st)
                      font.pixelSize: 11
                      font.bold: true
                      color: "#FFFFFF"
                    }
                  }
                }

                Text {
                  visible: summaryText !== ""
                  Layout.fillWidth: true
                  text: summaryText
                  font.pixelSize: 12
                  color: "#52525B"
                  wrapMode: Text.WordWrap
                }
              }
            }
          }

          Text {
            visible: missingPackDialog.allReadyOnDisk
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            font.bold: true
            color: "#0D9488"
            text: PackSync.tr("PackSyncAllReadyOnDisk")
          }

          RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 10

            Item { Layout.fillWidth: true }

            PackActionButton {
              text: PackSync.tr("PackSyncLater")
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: missingPackDialog.close()
            }

            PackActionButton {
              visible: missingPackDialog.allReadyOnDisk
              enabled: !PackSync.downloading && (PackSync.coreChanged || !PackSync.inStartedGame)
              primary: true
              accentColor: "#0D9488"
              text: PackSync.coreChanged ? PackSync.tr("PackSyncQuitGame") : PackSync.tr("PackSyncReturnLobby")
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: {
                missingPackDialog.close();
                PackSync.applyDownloadedPacks();
              }
            }

            PackActionButton {
              visible: !missingPackDialog.allReadyOnDisk
              primary: true
              accentColor: "#E81A62"
              text: PackSync.tr("PackSyncBgDownload")
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: root.downloadMissingPacks()
            }
          }
        }
      }
    }

  ToastManager {
    id: toast
    // 挂到窗口 Overlay 上，保证提示显示在禁将设置、创建房间等弹窗之上
    parent: Overlay.overlay ?? root
    // 提示只负责显示，不能吃掉弹窗空白处的点击，否则弹窗点外面关不掉
    enabled: false
    anchors.fill: parent
    anchors.bottomMargin: 10
  }

  Common.RoomInvitationPrompt {}

  // 在大厅空闲时显示称号 Toast，不打断对局或回放。
  Common.TitleGrantCard {
    canShow: !root.busy && !root.closing && mainStack.depth >= 2 && !RoomInvites.inRoom
             && !Config.replaying && Config.pendingTitleGrants.length > 0
  }

  PackDownloadBar {}

  Connections {
    target: PackSync
    function onMissingPacksPromptRequested(info) {
      root.openMissingPacksDialog(info);
    }
  }

  Loader {
    id: splashLoader
    anchors.fill: parent
  }

  Connections {
    target: Mediator
    function onCommandGot(sender, command, data) {
      let error = !["TitleProfile", "PlayerTitle", "PlayerTitlesSnapshot", "AchievementProfile", "TitleGranted", "CloudBanSchemes", "CloudBanSchemeLimits", "RoomInviteSettings", "RoomInvitePlayers", "RoomInviteResult", "RoomInvitation", "RoomInvitationClosed"].includes(command);
      if (root.canHandleCommand(command)) {
        root.handleCommand(sender, command, data);
        error = false;
      }

      for (let i = mainStack.depth; i >= 0; i--) {
        const page = mainStack.get(i, StackView.DontLoad);
        if (!page) continue;
        if (page.canHandleCommand(command)) {
          error = false;
          page.handleCommand(sender, command, data);
          break;
        }
      }
      // if (error) console.warn("Unknown command " + command + "!");
    }
  }

  function pushPage(sender, data) {
    const { component, prop } = data;
    mainStack.push(component, prop);
  }

  function popPage(sender, data) {
    mainStack.pop();
  }

  function showToast(sender, data) {
    toast.show(data);
  }

  function errorMessage(sender, data) {
    let log = Logic.translateErrorMsg(data, Config.language);
    if (log === data) {
      const tr = PackSync.tr(data);
      if (tr && tr !== data) log = tr;
    }

    console.log("ERROR: " + log);
    App.showToast(log, 5000);
    busy = false;
  }

  function errorDialog(sender, data) {
    let log = Logic.translateErrorMsg(data, Config.language);
    // 中文白名单提示已包含完整引导，跳过客户端内置的旧 help 副文案
    const orig = (Config.language && Config.language.startsWith("zh_") && data === "user name not in whitelist")
      ? ""
      : data;

    // console.log("ERROR: " + log);
    Cpp.showDialog("warning", log, orig);
    busy = false;
  }

  function errorPopup(sender, data) {
    if (data !== "" && !errDialog.messages.includes(data)) {
      errDialog.messages = errDialog.messages.concat([data]);
    }
    if (!errDialog.opened) {
      errDialog.open();
    }
  }

  function updateAvatar(sender, data) {
    App.setBusy(false);
    Self.avatar = data;
    App.showToast(Lua.tr("Update avatar done."));
  }

  function updatePassword(sender, data) {
    App.setBusy(false);
    if (data === "1")
      App.showToast(Lua.tr("Update password done."));
    else
      App.showToast(Lua.tr("Old password wrong!"), 5000);
  }

  function setServerSettings(sender, data) {
    const [ motd, hiddenPacks, enabledFeatures ] = data;
    Config.serverMotd = motd ?? "";
    const normHidden = PackSync.normalizeData(hiddenPacks);
    Config.serverHiddenPacks = Array.isArray(normHidden) ? normHidden : [];

    // 历史问题：相当多版本的data[2]是布尔，表示是否允许BOT
    if (typeof enabledFeatures !== "object" || enabledFeatures === null) {
      const enableBots = enabledFeatures;
      const features = [];

      if (enableBots) features.push("AddRobot");
      if (data[3]) features.push("ChangeRoom");

      Config.serverFeatures = features;

    } else {
      const normFeatures = PackSync.normalizeData(enabledFeatures);
      if (Array.isArray(normFeatures)) {
        Config.serverFeatures = normFeatures;
      }
    }
  }

  function setBusy(sender, data) {
    busy = data;
  }

  function addTotalGameTime(sender, data) {
    Config.totalTime++;
  }

  function backToStart(sender, data) {
    const preserveSession = !!(data && data.preserveSession === true);
    if (!preserveSession) {
      PackSync.resetSession();
    }
    while (mainStack.depth > 1) {
      App.quitPage();
    }

    tryUpdatePackage();
  }

  function setDownloadData(sender, data) {
    sheduledDownload = data;
  }

  function setPackCatalog(sender, data) {
    PackSync.applyCatalog(data);
  }

  function openMissingPacksDialog(info) {
    const packs = (info && Array.isArray(info.packs)) ? info.packs : [];
    if (packs.length === 0) return;
    missingPackDialog.roomId = info.roomId || 0;
    missingPackDialog.gameMode = info.gameMode || "";
    missingPackDialog.reason = info.reason || "";
    missingPackDialog.hasCardIdAlignmentExtra = !!info.hasCardIdAlignmentExtra;
    missingPackDialog.cardIdAlignmentPacks = (info && Array.isArray(info.cardIdAlignmentPacks))
      ? info.cardIdAlignmentPacks : [];
    missingPackDialog.cardIdAlignmentTriggerPacks =
      (info && Array.isArray(info.cardIdAlignmentTriggerPacks))
        ? info.cardIdAlignmentTriggerPacks : [];
    missingPackDialog.packs = packs;
    missingPackDialog.open();
  }

  function missingPacks(sender, rawData) {
    App.setBusy(false);
    const data = PackSync.normalizeData(rawData);
    if (!data) return;
    PackSync.promptMissingPacks(data);
  }

  function downloadMissingPacks() {
    const packs = (missingPackDialog.packs || []).slice();
    missingPackDialog.close();
    if (packs.length === 0) return;
    PackSync.enqueueDownload(packs);
  }

  function tryUpdatePackage() {
    if (!sheduledDownload) return;

    const raw = PackSync.normalizeData(sheduledDownload);
    sheduledDownload = null;

    // 兼容旧服务端的纯数组（QVariantList 归一化后再判 Array.isArray）；
    // 新服务端为 { mode, packs }
    let packs = raw;
    let disableUnlisted = true;
    if (!Array.isArray(raw)) {
      packs = (raw && Array.isArray(raw.packs)) ? raw.packs : [];
      // required 模式下只同步缺失的必需包，不要禁用玩家自己的其它扩展包
      disableUnlisted = !raw || raw.mode !== "required";
    }

    if (!Array.isArray(packs) || packs.length === 0) return;

    mainStack.push(Qt.createComponent("Fk.Pages.Common", "PackageDownload"), {
      syncMode: true,
      disableUnlisted: disableUnlisted,
      fromLoginSync: true,
      pendingSummary: packs,
    });
  }

  function chat(sender, data) {
    // jsonData: { string userName, string general, string time, string msg }
    const current = mainStack.currentItem;  // lobby or room
    const pid = data.sender;
    let userName = data.userName;
    const general = Lua.tr(data.general);
    const time = data.time;
    const msg = data.msg;

    if (Config.blockedUsers.indexOf(userName) !== -1) {
      return;
    }

    if (Config.hideScreenName) {
      userName = "";
      data.userName = "Player";
    }

    let text;
    if (general === "") {
      text = `<font color="#3598E8">[${time}] ${userName}:</font> ${msg}`;
    } else {
      text = `<font color="#3598E8">[${time}] ${userName}` +
      `(${general}):</font> ${msg}`;
    }

    if (current && typeof current.addToChat === "function") {
      current.addToChat(pid, data, text);
    }
  }

  function makeServerMessage(sender, data) {
    const current = mainStack.currentItem;  // lobby or room
    current.sendDanmu('<font color="grey"><b>[Server] </b></font>' + data);
  }

  Component.onCompleted: {
    Config.loadConf();
    confLoaded();

    tipList = Cpp.loadTips();

    addCallback(Command.PushPage, pushPage);
    addCallback(Command.PopPage, popPage);
    addCallback(Command.ShowToast, showToast);
    addCallback(Command.SetBusyUI, setBusy);

    addCallback(Command.ErrorMsg, errorMessage);
    addCallback(Command.ErrorDlg, errorDialog);
    // 此为cpp手误 不加入Command
    addCallback("ErrorDialog", errorPopup);

    addCallback(Command.UpdateAvatar, updateAvatar);
    addCallback(Command.UpdatePassword, updatePassword);
    addCallback(Command.SetServerSettings, setServerSettings);
    addCallback(Command.AddTotalGameTime, addTotalGameTime);

    addCallback(Command.UpdatePackage, setDownloadData);
    addCallback(Command.PackCatalog, setPackCatalog);
    addCallback(Command.MissingPacks, missingPacks);
    addCallback(Command.BackToStart, backToStart);

    // 后台增量下载与对局状态跟踪（全屏 PackageDownload 打开时自动让位，不影响旧流程）
    addCallback(Command.SetDownloadingPackage, (_, name) => {
      if (PackSync.downloading && !PackSync.blockingPageActive)
        PackSync.handleDownloadingPackage(name);
    });
    addCallback(Command.PackageTransferProgress, (_, d) => {
      if (PackSync.downloading && !PackSync.blockingPageActive)
        PackSync.handleTransferProgress(d);
    });
    addCallback(Command.PackageDownloadError, (_, msg) => {
      if (PackSync.downloading && !PackSync.blockingPageActive)
        PackSync.handleDownloadError(msg);
    });
    addCallback(Command.DownloadComplete, () => {
      if (PackSync.downloading && !PackSync.blockingPageActive)
        PackSync.handleDownloadComplete();
    });
    addCallback(Command.StartGame, () => { PackSync.inStartedGame = true; });
    addCallback(Command.GameOver, () => { PackSync.inStartedGame = false; });
    addCallback(Command.EnterLobby, () => { PackSync.inStartedGame = false; });
    addCallback(Command.ResetRoomPage, () => { PackSync.inStartedGame = false; });

    // FIXME: 放进一个Lobby和Room的共同基类内
    addCallback(Command.Chat, chat);
    addCallback(Command.ServerMessage, makeServerMessage);

    mainStack.push(Qt.createComponent("Fk.Pages.Common", "Init"));
    if (Config.firstRun) {
      Config.firstRun = false;
      mainStack.push(Qt.createComponent("Tutorial.qml").createObject());
    }
    if (!Cpp.debug) {
      splashLoader.source = "Splash.qml";
      splashLoader.item.disappeared.connect(() => {
        splashLoader.source = "";
      });
    }

    const tips = Backend.loadTips();
    tipList = tips.trim().split("\n");
  }
}
