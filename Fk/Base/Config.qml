// SPDX-License-Identifier: GPL-3.0-or-later

pragma Singleton
import QtQuick

QtObject {
  // TODO 全局变量堆一下 后面想办法
  property string libianName: "FZLiBian-S02"
  property string li2Name: "FZLiShu II-S06S"

  // Client configuration
  property real winX
  property real winY
  property real winWidth
  property real winHeight
  property real winScale
  property var conf: ({})
  property string lastLoginServer
  property list<string> preferredButtons: []
  //property var savedPassword: ({})
  property var favoriteServers: []
  property string lobbyBg
  property string roomBg
  property string bgmFile
  property string language
  // property list<string> disabledPack: []
  property string preferedMode
  property int preferedPlayerNum
  property var preferredFilter
  property string ladyImg
  property real bgmVolume
  property bool disableMsgAudio
  property bool disableGameOverAudio
  property bool hideUseless
  property bool hideObserverChatter
  property bool rotateTableCard
  property bool hidePresents
  property bool autoTarget
  property bool doubleClickUse
  property bool noSelfNullification
  property bool banChangeSkin
  property bool letSkinPause
  property bool reduceMjsEffects: false
  property bool hideAllTitles: false
  // property list<string> disabledGenerals: []
  // property list<var> disableGeneralSchemes: []
  // property int disableSchemeIdx: 0
  property list<var> disableSchemes: []
  property int currentDisableIdx: 0
  property var curScheme
  property list<string> shownPkg: []
  property list<string> favoriteGenerals: []
  property list<string> favoriteModes: []
  property list<string> enabledResourcePacks: []
  property var enabledUIPackages
  property string playerStyle: "jade"
  property int playerMotion: 2
  property var enabledSkins

  property int preferredTimeout

  property bool enableSuperDrag
  property bool hideScreenName

  // Online account data comes from the server; single-player previews are session-only.
  property string myTitle: ""
  property string myTitleId: ""
  property string myTitleStyle: ""
  property var ownedTitles: []
  property var playerTitles: ({})
  property bool titleServerSupported: false
  property bool titlePending: false
  property bool titleTestEdition: false
  property bool consoleStartRequested: false
  property Timer titleRequestTimer: Timer {
    interval: 5000
    onTriggered: {
      titlePending = false;
      App.showToast("称号更新超时，请重试");
      if (titleServerSupported) requestTitleProfile();
    }
  }

  function resetTitleSession() {
    myTitle = ""; myTitleId = ""; myTitleStyle = "";
    ownedTitles = []; playerTitles = ({});
    titleServerSupported = false; titlePending = false;
    titleRequestTimer.stop();
  }

  function titleForPlayer(id) {
    return playerTitles[String(id)] || { id: "", title: "", style: "" };
  }

  function applyPlayerTitle(data) {
    if (!data || typeof data.playerId !== "number") return;
    const next = Object.assign({}, playerTitles);
    next[String(data.playerId)] = {
      id: data.id || "", title: data.title || "", style: data.style || ""
    };
    playerTitles = next;
  }

  function applyTitleProfile(data) {
    // Qt QVariantList is array-like, but Array.isArray returns false for it.
    if (data && !Array.isArray(data.titles)) data = JSON.parse(JSON.stringify(data));
    if (!data || !Array.isArray(data.titles)) return;
    ownedTitles = data.titles;
    titleServerSupported = data.supported === true;
    const selected = data.equipped || {};
    myTitleId = selected.id || "";
    myTitle = selected.title || "";
    myTitleStyle = selected.style || "";
    applyPlayerTitle(Object.assign({ playerId: data.playerId }, selected));
    titlePending = false;
    titleRequestTimer.stop();
    if (data.ok === false) App.showToast(data.error || "称号更新失败");
  }

  function requestTitleProfile() {
    if (consoleStartRequested && !titleTestEdition) {
      TitleBank.refresh();
      applyTitleProfile(TitleBank.localProfile(Cpp.self.id, myTitleId));
    } else if (consoleStartRequested && titleTestEdition) {
      ClientInstance.notifyServer("LobbyTask", ["player_titles.test_console", { action: "profile" }]);
    } else if (titleServerSupported) {
      ClientInstance.notifyServer("GetTitleProfile", "");
    }
  }

  function equipTitle(id) {
    if (!titleServerSupported || titlePending) return;
    if (consoleStartRequested && !titleTestEdition) {
      applyTitleProfile(TitleBank.localProfile(Cpp.self.id, myTitleId, id));
      return;
    }
    titlePending = true;
    titleRequestTimer.restart();
    if (consoleStartRequested && titleTestEdition) {
      ClientInstance.notifyServer("LobbyTask", ["player_titles.test_console", { action: "equip", id: id }]);
    } else {
      ClientInstance.notifyServer("UpdateTitle", id);
    }
  }

  property bool firstRun: true
  property bool lobbyPackTipShown: false
  // 通过“管理版本”装过的附件（tag/algo/hash/size/at），用于识别同版本重发附件
  property var installedUpdate: ({})

  // Player property of client
  property string serverAddr
  property int serverPort
  property string screenName: ""
  property string password: ""
  // string => { roomId => config }
  property var roomConfigCache: ({})

  // Client data
  property string serverMotd: ""
  property list<string> serverHiddenPacks: []
  property list<string> serverFeatures: []
  // 服务器可用的扩展包目录：[{ name, url, hash, label, labelEn, packages, modes, boardGames, deps, ... }]
  property var serverPackCatalog: []
  property bool serverPackSyncSupported: false
  // 被服务器目录自动停用（非玩家手动禁用）的本地扩展，服务器重新提供时自动恢复启用
  property list<string> autoDisabledPacks: []

  function installedPacks() {
    try {
      const raw = (typeof Pacman !== "undefined" && Pacman && typeof Pacman.listPackages === "function")
        ? Pacman.listPackages() : "[]";
      const parsed = JSON.parse(raw || "[]");
      return Array.isArray(parsed) ? parsed : [];
    } catch (e) {
      return [];
    }
  }
  property string headerName: ""
  property int roomCapacity: 0
  property int roomTimeout: 0
  //property int roomChooseGeneralTimeout: 0
  property bool heg: false
  property bool observing: false
  property bool replaying: false
  property bool replayingShowCards: false
  property list<string> blockedUsers: []
  property int totalTime: 0 // FIXME: only for notifying

  onObservingChanged: Lua.setObserving(observing);
  onReplayingChanged: Lua.setReplaying(replaying);
  onReplayingShowCardsChanged: Lua.setReplayingShowCards(replayingShowCards);

  // onDisabledGeneralsChanged: {
  //   disableGeneralSchemes[disableSchemeIdx] = disabledGenerals;
  // }

  function findFavorite(addr, port) {
    for (const s of favoriteServers) {
      if (s.addr === addr && s.port === port) {
        return s;
      }
    }
    return undefined;
  }

  function removeFavorite(addr, port) {
    for (const i in favoriteServers) {
      const s = favoriteServers[i];
      if (s.addr === addr && s.port === port) {
        favoriteServers.splice(i, 1);
        saveConf();
        return;
      }
    }
  }

  function addFavorite(addr, port, name, username, password) {
    for (const i in favoriteServers) {
      const s = favoriteServers[i];
      if (s.addr === addr && s.port === port) {
        s.name = name;
        s.username = username;
        s.password = password;
        saveConf();
        return false;
      }
    }
    favoriteServers.unshift({ addr, port, name, username, password });
    saveConf();
    return true;
  }

  function loadConf() {
    conf = JSON.parse(Cpp.loadConf());
    winX = conf.winX ?? 100;
    winY = conf.winY ?? 100;
    winWidth = conf.winWidth || 960;
    winHeight = conf.winHeight || 540;
    lastLoginServer = conf.lastLoginServer ?? "127.0.0.1";
    preferredButtons = conf.preferredButtons ?? ["Generals Overview", "Cards Overview", "Modes Overview", "Replay"];
    //savedPassword = conf.savedPassword ?? {};
    favoriteServers = conf.favoriteServers ?? [];
    lobbyBg = conf.lobbyBg ?? Cpp.path + "/image/background";
    roomBg = conf.roomBg ?? Cpp.path + "/image/gamebg";
    bgmFile = conf.bgmFile ?? Cpp.path + "/audio/system/bgm.mp3";
    language = conf.language ?? (() => {
      let ret = Cpp.locale;
      if (ret.startsWith('zh_')) {
        return 'zh_CN';
      } else if (ret.startsWith('vi_')) {
        return 'vi_VN';
      } else {
        return 'en_US';
      }
    })();
    // disabledPack = conf.disabledPack ?? [ "test_p_0" ];
    preferedMode = conf.preferedMode ?? "aaa_role_mode";
    preferedPlayerNum = conf.preferedPlayerNum ?? 2;
    preferredFilter = conf.preferredFilter ?? {
      name: "", // 房间名
      id: "", // 房间ID
      modes : [], // 游戏模式
      full : 2, // 满员，0满，1未满，2不限
      hasPassword : 2, // 密码，0有，1无，2不限
    };
    ladyImg = conf.ladyImg ?? Cpp.path + "/image/lady";
    Cpp.setVolume(conf.effectVolume ?? 50.);
    bgmVolume = conf.bgmVolume ?? 50.;
    disableMsgAudio = conf.disableMsgAudio ?? false;
    disableGameOverAudio = conf.disableGameOverAudio ?? false;
    hideUseless = conf.hideUseless ?? false;
    hideObserverChatter = conf.hideObserverChatter ?? false;
    rotateTableCard = conf.rotateTableCard ?? false;
    hidePresents = conf.hidePresents ?? false;
    autoTarget = conf.autoTarget ?? false;
    doubleClickUse = conf.doubleClickUse ?? false;
    noSelfNullification = conf.noSelfNullification ?? false;
    banChangeSkin = conf.banChangeSkin ?? false;
    letSkinPause = conf.letSkinPause ?? false;
    reduceMjsEffects = conf.reduceMjsEffects ?? false;
    hideAllTitles = conf.hideAllTitles ?? false;
    preferredTimeout = conf.preferredTimeout ?? 15;
    enableSuperDrag = conf.enableSuperDrag ?? false;
    hideScreenName = conf.hideScreenName ?? false;
    firstRun = conf.firstRun ?? true;
    lobbyPackTipShown = conf.lobbyPackTipShown ?? false;
    installedUpdate = conf.installedUpdate ?? {};
    // disabledGenerals = conf.disabledGenerals ?? [];
    // disableGeneralSchemes = conf.disableGeneralSchemes ?? [ disabledGenerals ];
    // disableSchemeIdx = conf.disableSchemeIdx ?? 0;
    disableSchemes = conf.disableSchemes ?? [{
      name: "",
      banPkg: {},    // 被禁用的包，内部数据为 包名: 白名单武将名数组
      normalPkg: {},  // 未被禁用的包，内部数据为 包名: 黑名单武将名数组
      banCardPkg: [], // 被禁用的卡包
    }];
    currentDisableIdx = conf.currentDisableIdx ?? 0;
    curScheme = disableSchemes[currentDisableIdx];
    shownPkg = conf.shownPkg ?? [];
    favoriteGenerals = conf.favoriteGenerals ?? [];
    favoriteModes = conf.favoriteModes ?? [];
    blockedUsers = conf.blockedUsers ?? [];
    enabledResourcePacks = conf.enabledResourcePacks ?? [];
    enabledUIPackages = conf.enabledUIPackages ?? {};
    playerStyle = typeof conf.playerStyle === "string" ? conf.playerStyle : "jade";
    playerMotion = [0, 1, 2].includes(conf.playerMotion) ? conf.playerMotion : 2;
    enabledSkins = conf.enabledSkins ?? {};
    autoDisabledPacks = conf.autoDisabledPacks ?? [];
  }

  function saveConf() {
    conf.winX = winX;
    conf.winY = winY;
    conf.winWidth = winWidth;
    conf.winHeight = winHeight;
    conf.lastLoginServer = lastLoginServer;
    conf.preferredButtons = preferredButtons;
    //conf.savedPassword = savedPassword;
    conf.favoriteServers = favoriteServers;
    conf.lobbyBg = lobbyBg;
    conf.roomBg = roomBg;
    conf.bgmFile = bgmFile;
    conf.language = language;
    // conf.disabledPack = disabledPack;
    conf.preferedMode = preferedMode;
    conf.preferedPlayerNum = preferedPlayerNum;
    conf.preferredFilter = preferredFilter;
    conf.ladyImg = ladyImg;
    conf.effectVolume = Cpp.volume();
    conf.bgmVolume = bgmVolume;
    conf.disableMsgAudio = disableMsgAudio;
    conf.disableGameOverAudio = disableGameOverAudio;
    conf.hideUseless = hideUseless;
    conf.hideObserverChatter = hideObserverChatter;
    conf.rotateTableCard = rotateTableCard;
    conf.hidePresents = hidePresents;
    conf.autoTarget = autoTarget;
    conf.doubleClickUse = doubleClickUse;
    conf.noSelfNullification = noSelfNullification;
    conf.banChangeSkin = banChangeSkin;
    conf.letSkinPause = letSkinPause;
    conf.reduceMjsEffects = reduceMjsEffects;
    conf.hideAllTitles = hideAllTitles;
    conf.preferredTimeout = preferredTimeout;
    conf.enableSuperDrag = enableSuperDrag;
    conf.hideScreenName = hideScreenName;
    delete conf.myTitle;
    delete conf.ownedTitles;
    conf.firstRun = firstRun;
    conf.lobbyPackTipShown = lobbyPackTipShown;
    conf.installedUpdate = installedUpdate;
    // conf.disabledGenerals = disabledGenerals;
    // conf.disableGeneralSchemes = disableGeneralSchemes;
    // conf.disableSchemeIdx = disableSchemeIdx;
    disableSchemes[currentDisableIdx] = curScheme;
    conf.disableSchemes = disableSchemes;
    conf.shownPkg = shownPkg;
    conf.currentDisableIdx = currentDisableIdx;
    conf.favoriteGenerals = favoriteGenerals;
    conf.favoriteModes = favoriteModes;
    conf.blockedUsers = blockedUsers;
    conf.enabledResourcePacks = enabledResourcePacks;
    conf.enabledUIPackages = enabledUIPackages;
    conf.playerStyle = playerStyle;
    conf.playerMotion = playerMotion;
    conf.enabledSkins = enabledSkins;
    conf.autoDisabledPacks = autoDisabledPacks;

    Cpp.saveConf(JSON.stringify(conf, undefined, 2));
  }
}
