// SPDX-License-Identifier: GPL-3.0-or-later

pragma Singleton
import QtQuick

QtObject {
  id: root

  // 每次目录/本地包/后台下载状态变化时自增，供各页面绑定刷新
  property int revision: 0

  // PackageDownload 全屏页打开期间为 true，此时由 PackageDownload 处理下载回调
  property bool blockingPageActive: false

  // 是否正处于已开局的对局中（用于避免在打牌中途打断重连）
  property bool inStartedGame: false

  // 后台增量下载队列状态
  property bool downloading: false
  property var tasks: []
  property int currentIndex: -1
  property int completedCount: 0
  property int errorCount: 0
  property string activePackName: ""
  property string activePackTitle: ""
  property string activeProgressText: ""
  property bool pendingReconnect: false
  property bool coreChanged: false
  property bool barDismissed: false
  property bool justReconnected: false
  property int unlistedDisabledCount: 0
  property int unlistedReenabledCount: 0

  // 本次会话内已下载/更新/启用但尚未重连加载到 Lua VM 的包名集合
  property var downloadedNames: ({})
  property var _loadedExtsCache: null

  // 记录最近尝试进入的房间信息（辅助提示）
  property int lastRoomId: 0
  property string lastRoomPassword: ""

  // 最近一次 EnterRoom/ChangeRoom 时服务端回显的完整房间设置（QML 侧已转为普通 JS 对象）。
  // 缺失包横幅优先使用它，避免 Lua 代理表读取差异导致 disabledPack 丢失而误报全部可选包。
  property var roomSettings: null

  // 内部批处理状态（支持新客户端 loadSummary 选择性同步，以及旧客户端队列降级）
  property var _activeBatchNames: []
  property var _pendingBatch: []
  property bool _usingLegacyQueue: false
  property var _legacyQueue: []
  property int _legacyIndex: 0

  // 触发 RootPage 统一缺失包弹窗
  signal missingPacksPromptRequested(var info)

  function normalizeData(raw) {
    if (raw === null || raw === undefined) return raw;
    try {
      return JSON.parse(JSON.stringify(raw));
    } catch (e) {
      return raw;
    }
  }

  // 服务端回显的房间设置统一在这里落地，供房内缺失包横幅使用
  function setRoomSettings(settings) {
    roomSettings = normalizeData(settings) || null;
    revision++;
  }

  // disabledPack 经 Lua/QML 传递后可能是数组、QVariantList、JSON 字符串或数字键对象，统一还原为字符串数组
  function normalizeDisabledPack(raw) {
    if (raw && typeof raw !== "string" && typeof raw.length === "number") {
      const out = [];
      for (let i = 0; i < raw.length; i++) {
        if (typeof raw[i] === "string") out.push(raw[i]);
      }
      return out;
    }
    if (typeof raw === "string") {
      try {
        const parsed = JSON.parse(raw);
        return Array.isArray(parsed) ? parsed.filter(v => typeof v === "string") : [];
      } catch (e) {
        return [];
      }
    }
    if (raw && typeof raw === "object") {
      const keys = Object.keys(raw).filter(k => /^\d+$/.test(k));
      keys.sort((a, b) => Number(a) - Number(b));
      const out = [];
      for (let i = 0; i < keys.length; i++) {
        const v = raw[keys[i]];
        if (typeof v === "string") out.push(v);
      }
      return out;
    }
    return [];
  }

  function applyCatalog(rawData) {
    _loadedExtsCache = null;
    const normalized = normalizeData(rawData);
    const list = Array.isArray(normalized) ? normalized : [];
    // 清理扩展声明中服务器上并不存在或已隐藏的依赖，确保缺失不存在的依赖不会阻塞开房
    const catalogNames = {};
    for (let i = 0; i < list.length; i++) {
      if (list[i] && list[i].name) catalogNames[String(list[i].name)] = true;
    }
    const hiddenSet = {};
    const hidden = Config.serverHiddenPacks || [];
    for (let i = 0; i < hidden.length; i++) hiddenSet[String(hidden[i])] = true;
    const builtins = _builtinExtensionSet();
    for (let i = 0; i < list.length; i++) {
      const e = list[i];
      if (!e || !Array.isArray(e.deps)) continue;
      e.deps = e.deps.filter(d => {
        const dep = d ? String(d) : "";
        return dep && dep !== e.name && !!catalogNames[dep] && !hiddenSet[dep] && !builtins[dep];
      });
    }
    Config.serverPackCatalog = list;
    Config.serverPackSyncSupported = true;
    disableUnlistedLocalPacks();
    revision++;
  }

  function _builtinExtensionSet() {
    return {
      "freekill-core": true,
      "standard": true,
      "standard_cards": true,
      "maneuvering": true,
      "test": true,
    };
  }

  // 判断某个扩展包目录在当前服务器是否可用（按需同步模式下隐藏其它服务器残留的本地扩展）
  function isExtensionAllowedOnServer(extName) {
    if (!Config.serverPackSyncSupported) return true;
    if (!extName) return false;
    const name = String(extName);
    const hidden = Config.serverHiddenPacks || [];
    if (hidden.includes(name)) return false;
    if (_builtinExtensionSet()[name]) return true;
    return catalogByName(name) !== null;
  }

  // 单个子包是否属于服务器提供的扩展：先按扩展名判断，再查目录里声明的小包名。
  function isPackAllowedOnServer(pkgName) {
    if (!Config.serverPackSyncSupported) return true;
    const name = String(pkgName || "");
    if (!name) return false;
    if (isExtensionAllowedOnServer(name)) return true;
    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e) continue;
      const sps = Array.isArray(e.packages) ? e.packages : [];
      for (let j = 0; j < sps.length; j++) {
        if (sps[j] && String(sps[j].name) === name) return true;
      }
    }
    return false;
  }

  function _catalogHasMetadata() {
    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e) continue;
      if ((Array.isArray(e.modes) && e.modes.length > 0)
          || (Array.isArray(e.packages) && e.packages.length > 0)) {
        return true;
      }
    }
    return false;
  }

  // 判断某个游戏模式在当前服务器是否真实存在（拦截跨服残留的本地模式，避免选择服务器未安装的模式开房）
  function isModeAllowedOnServer(modeId) {
    if (!Config.serverPackSyncSupported) return true;
    if (!modeId) return false;
    const modeStr = String(modeId);
    const catInfo = findModeCatalogInfo(modeStr);
    if (catInfo) {
      const hidden = Config.serverHiddenPacks || [];
      return !hidden.includes(catInfo.entry.name);
    }
    // 不在服务器目录里的模式，检查所属扩展：
    // 1) 内置核心包且未被服务器隐藏时允许（如标准身份模式）；
    // 2) 若服务器刚刷新扩展尚未完成元信息预热（PackCatalog 暂不含 modes/packages），
    //    退化为按扩展目录名是否在服务器清单内判断，避免把本服已装模式全部误隐藏。
    if (typeof Lua !== "undefined" && typeof Lua.fn === "function") {
      try {
        const ext = Lua.fn(`function(m)
          if Fk.mode2ext and Fk.mode2ext[m] then
            return Fk.mode2ext[m]
          end
          for _, pkgName in ipairs(Fk.package_names or {}) do
            local pkg = Fk.packages and Fk.packages[pkgName]
            if pkg and pkg.game_modes then
              for _, gm in ipairs(pkg.game_modes) do
                if gm.name == m then
                  return pkg.extensionName or (Fk.pkg2ext and Fk.pkg2ext[pkgName]) or pkgName
                end
              end
            end
          end
          return nil
        end`)(modeStr);
        if (ext) {
          const extName = String(ext);
          if (_builtinExtensionSet()[extName]) {
            const hidden = Config.serverHiddenPacks || [];
            return !hidden.includes(extName);
          }
          if (!_catalogHasMetadata()) {
            return isExtensionAllowedOnServer(extName);
          }
        }
      } catch (e) {}
    }
    return false;
  }

  function _loadedExtensionSet() {
    if (_loadedExtsCache !== null) return _loadedExtsCache;
    if (typeof Lua === "undefined" || typeof Lua.fn !== "function") return null;
    try {
      const csv = Lua.fn(`function()
        if not Fk then return nil end
        local seen, out = {}, {}
        local function add(n)
          if type(n) == "string" and n ~= "" and not seen[n] then
            seen[n] = true
            out[#out + 1] = n
          end
        end
        for _, n in ipairs(Fk.extension_names or {}) do add(n) end
        for n in pairs(Fk.extensions or {}) do add(n) end
        for n in pairs(Fk.extension_deps or {}) do add(n) end
        return table.concat(out, ",")
      end`)();
      if (typeof csv !== "string") return null;
      const set = _builtinExtensionSet();
      if (csv !== "") {
        const parts = csv.split(",");
        for (let i = 0; i < parts.length; i++) {
          if (parts[i]) set[parts[i]] = true;
        }
      }
      _loadedExtsCache = set;
      return set;
    } catch (e) {
      return null;
    }
  }

  // 沿旧版全量同步的做法：服务器没有的本地扩展在下次启动时不再加载。
  // 只记录由这里自动停用的包；服务器之后重新提供时自动恢复，避免连带影响其它服务器与单机。
  function disableUnlistedLocalPacks() {
    const cat = Config.serverPackCatalog || [];
    if (cat.length === 0) return;

    const allowed = _builtinExtensionSet();
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && cat[i].name) allowed[String(cat[i].name)] = true;
    }
    const hidden = Config.serverHiddenPacks || [];
    for (let i = 0; i < hidden.length; i++) allowed[String(hidden[i])] = true;

    let list = [];
    try {
      list = JSON.parse(Pacman.getPackSummary() || "[]");
    } catch (e) {
      return;
    }
    const enabled = {};
    for (let i = 0; i < list.length; i++) {
      const name = list[i] && String(list[i].name || "");
      if (name) enabled[name] = true;
    }

    const loadedExts = _loadedExtensionSet() || {};

    // 之前被本机制停用、现在服务器又提供的扩展：恢复启用（玩家手动禁用的不会进这个列表）
    const auto = Config.autoDisabledPacks || [];
    const stillAuto = [];
    const reEnabledNames = [];
    if (auto.length > 0) {
      const installed = installedMap();
      for (let i = 0; i < auto.length; i++) {
        const name = String(auto[i] || "");
        if (!name) continue;
        if (allowed[name]) {
          if (!enabled[name] && installed[name]) {
            Pacman.enablePack(name);
            reEnabledNames.push(name);
          }
        } else {
          stillAuto.push(name);
        }
      }
    }

    const extra = [];
    for (let i = 0; i < list.length; i++) {
      const name = list[i] && String(list[i].name || "");
      if (name && !allowed[name]) extra.push(name);
    }

    if (extra.length > 0) {
      for (let i = 0; i < extra.length; i++) Pacman.disablePack(extra[i]);
      console.warn("[PackSync] 已停用服务器未提供的本地扩展包：", formatPackNamesForLog(extra));
      unlistedDisabledCount = extra.length;
      App.showToast(tr("PackSyncUnlistedDisabled").arg(extra.length));
      // 若停用的残留扩展里包含已加载的卡牌包，直接拉起悬浮条方便一键退出重连
      if (loadedUnlistedCardPacks().length > 0) {
        pendingReconnect = true;
        barDismissed = false;
      }
    }
    if (reEnabledNames.length > 0) {
      console.warn("[PackSync] 已重新启用服务器恢复提供的本地扩展包：", formatPackNamesForLog(reEnabledNames));
      unlistedReenabledCount = reEnabledNames.length;
      const nextDn = Object.assign({}, downloadedNames);
      let needReconnectForReenabled = false;
      for (let i = 0; i < reEnabledNames.length; i++) {
        const n = reEnabledNames[i];
        if (!loadedExts[n]) {
          nextDn[n] = true;
          needReconnectForReenabled = true;
        }
      }
      if (needReconnectForReenabled) {
        downloadedNames = nextDn;
        pendingReconnect = true;
        barDismissed = false;
      }
      App.showToast(tr("PackSyncUnlistedReenabled").arg(reEnabledNames.length));
    }

    if (extra.length === 0 && reEnabledNames.length === 0 && auto.length === stillAuto.length) return;

    const seen = {};
    const merged = [];
    for (let i = 0; i < stillAuto.length; i++) {
      if (!seen[stillAuto[i]]) {
        seen[stillAuto[i]] = true;
        merged.push(stillAuto[i]);
      }
    }
    for (let i = 0; i < extra.length; i++) {
      if (!seen[extra[i]]) {
        seen[extra[i]] = true;
        merged.push(extra[i]);
      }
    }
    Config.autoDisabledPacks = merged;
    try {
      Config.saveConf();
    } catch (e) {}
  }

  function resetSession() {
    _loadedExtsCache = null;
    Config.serverPackCatalog = [];
    Config.serverPackSyncSupported = false;
    inStartedGame = false;
    justReconnected = false;
    downloadedNames = ({});
    unlistedDisabledCount = 0;
    unlistedReenabledCount = 0;
    lastRoomId = 0;
    lastRoomPassword = "";
    roomSettings = null;
    if (!downloading) {
      pendingReconnect = false;
    }
    revision++;
  }

  function rememberRoomAttempt(roomId, pw) {
    lastRoomId = roomId || 0;
    lastRoomPassword = pw || "";
  }

  function bumpRevision() {
    revision++;
  }

  function isEnglish() {
    return String(Config.language || "").startsWith("en");
  }

  // 双重回退翻译：优先 Lua.tr（大厅/房内实时跟随语言包），
  // 当 ClientInstance 尚未创建或正在重连时自动回退到内置中英文词表，杜绝显示原始 key 或英文漏翻。
  readonly property var _fallbackZh: ({
    "Server Packs": "服务器扩展包",
    "PackSyncUnsupported": "当前服务器不支持按需扩展包同步。",
    "PackSyncNotConnected": "连接服务器后，这里会显示服务器使用的扩展包。",
    "PackSyncAllReady": "服务器使用的扩展包均已安装且版本一致。",
    "PackSyncSummary": "服务器共 %1 个扩展包，本机已就绪 %2 个，待处理 %3 个",
    "PackSyncMissingOnly": "仅缺失/待更新",
    "PackSyncShowAll": "全部",
    "PackSyncSearchPlaceholder": "搜索扩展包、模式、武将包或卡牌包…",
    "PackSyncRefresh": "刷新检测",
    "PackSyncDownloadAll": "下载全部缺失",
    "PackSyncDownload": "下载",
    "PackSyncUpdate": "更新",
    "PackSyncEnable": "启用",
    "PackSyncFix": "修复",
    "PackSyncRemove": "删除",
    "PackSyncRemoveConfirm": "确定删除扩展包 %1？删除后需要重新下载才能进入使用该扩展的服务器/房间。",
    "PackSyncRequiredTag": "必需",
    "PackSyncStatusMissing": "未安装",
    "PackSyncStatusOutdated": "版本不一致",
    "PackSyncStatusDisabled": "本地已禁用",
    "PackSyncStatusReady": "已就绪",
    "PackSyncStatusQueued": "等待下载",
    "PackSyncStatusDownloading": "下载中",
    "PackSyncStatusDownloaded": "已下载（待生效）",
    "PackSyncStatusError": "下载失败",
    "PackSyncModesPrefix": "模式：",
    "PackSyncGeneralsPrefix": "武将：",
    "PackSyncCardsPrefix": "卡牌：",
    "PackSyncDepsPrefix": "依赖：",
    "PackSyncGeneralCount": "%1名武将",
    "PackSyncCardCount": "%1张卡牌",
    "PackSyncBgDownload": "后台下载",
    "PackSyncLater": "稍后",
    "PackSyncCancel": "取消",
    "Sync Local Packs": "同步本地扩展包",
    "Local packages synced.": "本地扩展包已同步。",
    "A sync is in progress, please try again later.": "正在同步中，请稍后再试。",
    "PackSyncClose": "关闭",
    "PackSyncRetryFailed": "重试失败项",
    "PackSyncDetails": "详情",
    "PackSyncDownloadingPill": "下载扩展包 (%1/%2)：%3",
    "PackSyncDonePill": "%1 个扩展包已下载就绪",
    "PackSyncCoreChangedPill": "核心包已更新，需退出游戏重连",
    "PackSyncUnlistedDisabled": "已停用服务器未提供的本地扩展（%1 个），退出游戏重连后生效",
    "PackSyncUnlistedReenabled": "已重新启用服务器提供的本地扩展（%1 个），退出游戏重连后生效",
    "PackSyncUnlistedCardRestart": "本机加载了服务器未提供的卡牌扩展，卡牌编号可能错乱，请退出游戏重连后再开始游戏",
    "PackSyncUnlistedCardRestartBanner": "本机加载了服务器未提供的卡牌扩展（%1 个），卡牌编号可能错乱，请退出游戏重连后再准备或开始游戏",
    "PackSyncCardAlignDisabledMissing": "本机缺少卡牌扩展包「%1」，为避免卡牌编号错乱，已自动禁用其后的卡牌扩展：%2",
    "PackSyncCardAlignDisabledReconnect": "卡牌扩展包「%1」需退出游戏重连后才生效，为避免卡牌编号错乱，已临时禁用其后的卡牌扩展：%2",
    "PackSyncCardAlignDisabledDisabled": "卡牌扩展包「%1」在本机未启用，为避免卡牌编号错乱，已自动禁用其后的卡牌扩展：%2",
    "PackSyncCardAlignDisabledOutdated": "卡牌扩展包「%1」版本与服务器不一致，为避免卡牌编号错乱，已自动禁用其后的卡牌扩展：%2",
    "PackSyncModeNotOnServer": "当前服务器未安装该游戏模式",
    "PackSyncServerSwitchedPill": "已同步服务器扩展配置，退出重连后生效",
    "PackSyncErrorPill": "%1 个扩展包下载失败，点击查看",
    "PackSyncQuitGame": "退出游戏重连",
    "PackSyncReturnLobby": "返回服务器大厅",
    "PackSyncWaitGameOver": "对局结束后可退出游戏重连生效",
    "PackSyncAppliedToast": "扩展包已加载完成",
    "PackSyncQueuedToast": "已加入后台下载队列（%1 个扩展包）",
    "PackSyncEnabledToast": "已启用本地扩展包，退出游戏重连后生效",
    "PackSyncRoomMissingTitle": "当前房间缺少所需扩展包",
    "PackSyncRoomSyncTitle": "需要同步到该房间的扩展包版本",
    "PackSyncReadyMissingDesc": "本房间（%1）需要以下扩展包，下载并退出游戏重连后即可准备开始游戏：",
    "PackSyncStartMissingDesc": "无法开始游戏：你缺少本房间（%1）所需的以下扩展包：",
    "PackSyncObserveMissingDesc": "旁观本房间（%1）需要以下扩展包，下载并退出游戏重连后即可观战：",
    "PackSyncObserveSyncDesc": "该房间（%1）使用的是更新前的扩展包版本，将以下扩展包同步到房间版本后，退出游戏重连即可旁观：",
    "PackSyncRoomChangedDesc": "房主修改了房间配置（%1），需要以下扩展包才能继续游戏：",
    "PackSyncCreateMissingDesc": "创建「%1」房间需要以下扩展包（含必要依赖），是否立即后台下载？",
    "PackSyncModeMissingDesc": "游玩「%1」模式需要先下载以下扩展包：",
    "PackSyncCardIdConflictDesc": "本房间启用了扩展卡牌包，为避免卡牌编号错乱，需要同步以下前置卡牌扩展包：",
    "PackSyncCardPrereqMissingTitle": "缺少前置卡牌扩展包",
    "PackSyncCardPrereqMissingDesc": "本房间启用的后续卡牌扩展包「%1」需要先补齐缺失的前置卡牌扩展包「%2」，否则会导致卡牌编号错乱：",
    "PackSyncWaitingBanner": "本房间缺少 %1 个所需扩展包，暂时无法准备或开始游戏",
    "PackSyncViewAndDownload": "查看并下载",
    "PackSyncMissingTag": "缺包",
    "PackSyncNotInstalledTag": "未安装 · 点击下载",
    "PackSyncCreateBanner": "服务器还有 %1 个扩展包未安装或版本不一致（含 %2 个模式、%3 个武将/卡牌扩展）",
    "PackSyncMissingGeneralPacks": "服务器可用但本地缺失的武将扩展包",
    "PackSyncMissingCardPacks": "服务器可用但本地缺失的卡牌扩展包",
    "PackSyncAllReadyOnDisk": "所需扩展包已下载或启用就绪，重新连接服务器即可生效。",
    "PackSyncNoMatch": "没有找到匹配的扩展包",
    "PackSyncResolvingDeltas": "正在解析增量 %1/%2",
    "PackSyncReceivingProgress": "正在下载 %1/%2 (%3 KiB)",
    "PackSyncErrDirty": "工作区有未保存修改，可清理后重新下载",
    "PackSyncErrNotEmpty": "目标目录非空，请清理后重试",
    "PackSyncErrNoFile": "本地目录异常，可清理后重新下载",
    "PackSyncErrAuth": "仓库地址不可访问",
    "PackSyncErrNoCommit": "未找到服务器指定的提交版本",
    "PackSyncErrNetwork": "网络连接失败，请稍后重试",
    "PackSyncErrEmptyUrl": "扩展包仓库地址为空",
    "PackSyncErrVerify": "下载完成后校验失败，请重试",
    "PackSyncErrFailed": "下载失败或仓库不可用",
    "Download Server Packs": "下载服务器扩展包",
    "Server packs available for download": "可下载的服务器扩展包",
    "No server pack to download. Please connect to a server first.": "暂无可下载的服务器扩展包，请先连接服务器。",
    "Download": "下载",
    "Update": "更新",
    "Cancel": "取消",
    "Invalid game mode": "无效的游戏模式",
    "Some players are missing expansion packs!": "有玩家缺少当前房间所需的扩展包，无法开始游戏！",
    "Server expansion packs need to be downloaded or updated. Please download them and reconnect.": "服务器扩展包需要下载或更新，请下载完成后重新连接。",
    "Missing required expansion packs. Please download them and reconnect.": "缺少服务器必需扩展包，请下载完成后退出游戏重连。",
    "Missing required expansion packs. Please download them and quit the game and reconnect.": "缺少服务器必需扩展包，请下载完成后退出游戏重连。",
    "PackChangedFallback": "<br><br>扩展包有更新，需要退出游戏重连后生效。",
    "LobbyMissingPacksTip": "您有缺失的扩展包，可点击左上角头像，在“服务器扩展包”页面下载。",
  })

  readonly property var _fallbackEn: ({
    "Server Packs": "Server Packs",
    "PackSyncUnsupported": "This server does not support on-demand expansion pack sync.",
    "PackSyncNotConnected": "Connect to a server to inspect its available expansion packs.",
    "PackSyncAllReady": "All expansion packs used by this server are installed and up to date.",
    "PackSyncSummary": "%1 server pack(s): %2 ready, %3 missing/outdated",
    "PackSyncMissingOnly": "Missing Only",
    "PackSyncShowAll": "All",
    "PackSyncSearchPlaceholder": "Search packs, modes, general or card packs...",
    "PackSyncRefresh": "Refresh",
    "PackSyncDownloadAll": "Download All Missing",
    "PackSyncDownload": "Download",
    "PackSyncUpdate": "Update",
    "PackSyncEnable": "Enable",
    "PackSyncFix": "Fix",
    "PackSyncRemove": "Remove",
    "PackSyncRemoveConfirm": "Remove expansion pack %1? You will need to download it again to join servers/rooms that use it.",
    "PackSyncRequiredTag": "Required",
    "PackSyncStatusMissing": "Not Installed",
    "PackSyncStatusOutdated": "Outdated",
    "PackSyncStatusDisabled": "Disabled Locally",
    "PackSyncStatusReady": "Ready",
    "PackSyncStatusQueued": "Queued",
    "PackSyncStatusDownloading": "Downloading",
    "PackSyncStatusDownloaded": "Downloaded (Reconnect)",
    "PackSyncStatusError": "Failed",
    "PackSyncModesPrefix": "Modes: ",
    "PackSyncGeneralsPrefix": "Generals: ",
    "PackSyncCardsPrefix": "Cards: ",
    "PackSyncDepsPrefix": "Requires: ",
    "PackSyncGeneralCount": "%1 generals",
    "PackSyncCardCount": "%1 cards",
    "PackSyncBgDownload": "Download in Background",
    "PackSyncLater": "Later",
    "PackSyncCancel": "Cancel",
    "PackSyncClose": "Close",
    "PackSyncRetryFailed": "Retry Failed",
    "PackSyncDetails": "Details",
    "PackSyncDownloadingPill": "Downloading (%1/%2): %3",
    "PackSyncDonePill": "%1 pack(s) ready",
    "PackSyncCoreChangedPill": "Core updated; quit and reconnect",
    "PackSyncUnlistedDisabled": "Disabled %1 local pack(s) not provided by this server; quit and reconnect to apply",
    "PackSyncUnlistedReenabled": "Re-enabled %1 local pack(s) now provided by this server; quit and reconnect to apply",
    "PackSyncUnlistedCardRestart": "Local card packs not provided by this server are loaded. Quit the game and reconnect before starting to avoid card ID mismatches.",
    "PackSyncUnlistedCardRestartBanner": "%1 local card pack(s) not provided by this server are loaded. Quit the game and reconnect before readying or starting to avoid card ID mismatches.",
    "PackSyncCardAlignDisabledMissing": "Card pack \"%1\" is not installed. To avoid card ID mismatches, the card packs after it have been disabled: %2",
    "PackSyncCardAlignDisabledReconnect": "Card pack \"%1\" takes effect only after reconnecting. To avoid card ID mismatches, the card packs after it have been disabled for now: %2",
    "PackSyncCardAlignDisabledDisabled": "Card pack \"%1\" is disabled locally. To avoid card ID mismatches, the card packs after it have been disabled: %2",
    "PackSyncCardAlignDisabledOutdated": "Card pack \"%1\" is out of date compared with the server. To avoid card ID mismatches, the card packs after it have been disabled: %2",
    "PackSyncModeNotOnServer": "This game mode is not installed on the current server.",
    "PackSyncServerSwitchedPill": "Server pack list synced; quit and reconnect to apply",
    "PackSyncErrorPill": "%1 pack(s) failed — click for details",
    "PackSyncQuitGame": "Quit & Reconnect",
    "PackSyncReturnLobby": "Return to Server Lobby",
    "PackSyncWaitGameOver": "Quit and reconnect after this match ends",
    "PackSyncAppliedToast": "Expansion packs loaded",
    "PackSyncQueuedToast": "Added %1 pack(s) to background download queue",
    "PackSyncEnabledToast": "Enabled local pack(s); quit and reconnect to apply",
    "PackSyncRoomMissingTitle": "Missing Required Expansion Packs",
    "PackSyncRoomSyncTitle": "Sync Expansion Packs to This Room's Versions",
    "PackSyncReadyMissingDesc": "This room (%1) requires the following packs. Download, then quit and reconnect to ready up:",
    "PackSyncStartMissingDesc": "Cannot start game: you are missing packs required by this room (%1):",
    "PackSyncObserveMissingDesc": "Observing this room (%1) requires the following packs. Download, then quit and reconnect to observe:",
    "PackSyncObserveSyncDesc": "This room (%1) is running pack versions from before an update. Sync the following packs to the room's versions, then quit and reconnect to observe:",
    "PackSyncRoomChangedDesc": "Room settings changed (%1). The following packs are required:",
    "PackSyncCreateMissingDesc": "Creating a \"%1\" room requires the following packs (including dependencies). Download in background?",
    "PackSyncModeMissingDesc": "Playing \"%1\" requires downloading the following packs first:",
    "PackSyncCardIdConflictDesc": "This room enables extension card packs. To keep card IDs synchronized, these preceding card packs are required:",
    "PackSyncCardPrereqMissingTitle": "Missing Prerequisite Card Packs",
    "PackSyncCardPrereqMissingDesc": "Later card packs enabled by this room (%1) require these missing prerequisite card packs first to keep card IDs synchronized: %2",
    "PackSyncWaitingBanner": "Missing %1 required pack(s) for this room; cannot ready or start yet",
    "PackSyncViewAndDownload": "View & Download",
    "PackSyncMissingTag": "Missing",
    "PackSyncNotInstalledTag": "Not Installed · Download",
    "PackSyncCreateBanner": "%1 server pack(s) missing or outdated (%2 mode(s), %3 general/card pack(s))",
    "PackSyncMissingGeneralPacks": "Missing Server General Pack Extensions",
    "PackSyncMissingCardPacks": "Missing Server Card Pack Extensions",
    "PackSyncAllReadyOnDisk": "These packs are already downloaded/enabled locally. Reconnect to apply.",
    "PackSyncNoMatch": "No matching packages",
    "PackSyncResolvingDeltas": "Resolving deltas %1/%2",
    "PackSyncReceivingProgress": "Downloading %1/%2 (%3 KiB)",
    "PackSyncErrDirty": "Workspace has unsaved changes; clean and retry",
    "PackSyncErrNotEmpty": "Directory exists and is not empty; clean and retry",
    "PackSyncErrNoFile": "Local directory broken; clean and retry",
    "PackSyncErrAuth": "Repository URL is inaccessible",
    "PackSyncErrNoCommit": "Requested commit version not found on remote",
    "PackSyncErrNetwork": "Network connection failed; please retry later",
    "PackSyncErrEmptyUrl": "Package repository URL is empty",
    "PackSyncErrVerify": "Package verification failed after download",
    "PackSyncErrFailed": "Download failed or repository unavailable",
    "Sync Local Packs": "Sync Local Packs",
    "Local packages synced.": "Local packages synced.",
    "A sync is in progress, please try again later.": "A sync is in progress, please try again later.",
    "Download Server Packs": "Download Server Packs",
    "Server packs available for download": "Server packs available for download",
    "No server pack to download. Please connect to a server first.": "No server pack to download. Please connect to a server first.",
    "Download": "Download",
    "Update": "Update",
    "Cancel": "Cancel",
    "Invalid game mode": "Invalid game mode",
    "Some players are missing expansion packs!": "Some players are missing expansion packs required by this room!",
    "Server expansion packs need to be downloaded or updated. Please download them and reconnect.": "Server expansion packs need to be downloaded or updated. Please download them and reconnect.",
    "Missing required expansion packs. Please download them and reconnect.": "Missing required expansion packs. Please download them and reconnect.",
    "Missing required expansion packs. Please download them and quit the game and reconnect.": "Missing required expansion packs. Please download them, then quit the game and reconnect.",
    "PackChangedFallback": "<br><br>Expansion packs have been updated. Please quit the game and reconnect to apply.",
    "LobbyMissingPacksTip": "Some server packs are missing. Click the avatar at the top-right corner to download them on the \"Server Packs\" page.",
    "Tip": "Tip",
  })

  function tr(key) {
    if (!key) return "";
    if (typeof Lua !== "undefined" && Lua && typeof Lua.tr === "function") {
      const luaText = Lua.tr(key);
      if (luaText && luaText !== key) return luaText;
    }
    const tbl = isEnglish() ? _fallbackEn : _fallbackZh;
    return tbl[key] || key;
  }

  function localizedLabel(item) {
    if (!item) return "";
    if (typeof item === "string") return item;
    if (isEnglish()) {
      return item.labelEn || item.label || item.name || "";
    }
    return item.label || item.labelEn || item.name || "";
  }

  // 日志用：尽量把包名/子包名翻译成当前语言，翻译不到时保留原名
  function formatPackNamesForLog(list) {
    const arr = Array.isArray(list) ? list : [];
    const out = [];
    for (let i = 0; i < arr.length; i++) {
      const item = arr[i];
      const raw = typeof item === "string"
        ? item
        : (item && item.name ? String(item.name) : "");
      if (!raw) continue;
      let label = "";
      if (item && typeof item === "object" && item.name) {
        label = localizedLabel(item);
      }
      if (!label || label === raw) {
        const cat = catalogByName(raw);
        if (cat) label = localizedLabel(cat);
        else {
          const catList = Config.serverPackCatalog || [];
          for (let j = 0; j < catList.length && (!label || label === raw); j++) {
            const e = catList[j];
            if (!e || !Array.isArray(e.packages)) continue;
            for (let k = 0; k < e.packages.length; k++) {
              const sp = e.packages[k];
              if (sp && sp.name === raw) {
                label = localizedLabel(sp);
                break;
              }
            }
          }
        }
      }
      if ((!label || label === raw) && typeof Lua !== "undefined"
          && Lua && typeof Lua.tr === "function") {
        try {
          const t = Lua.tr(raw);
          if (t && t !== raw) label = t;
        } catch (e) {}
      }
      if (!label) label = raw;
      out.push(label);
    }
    return out.join("、");
  }

  function installedMap() {
    const map = {};
    const list = Config.installedPacks();
    // 数据库中 enabled=1 但目录已被删除的残留记录不算已安装
    let alive = null;
    if (typeof Lua !== "undefined" && Lua.fn) {
      const names = [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (it && it.name && isEntryEnabled(it)) names.push(String(it.name));
      }
      if (names.length > 0) {
        try {
          const joined = Lua.fn(`function(csv)
            if not FileIO or not FileIO.isDir or not FileIO.exists then return nil end
            local out = {}
            for n in string.gmatch(csv, "[^,]+") do
              if FileIO.isDir("packages/" .. n) and FileIO.exists("packages/" .. n .. "/init.lua") then
                out[#out + 1] = n
              end
            end
            return table.concat(out, ",")
          end`)(names.join(","));
          if (typeof joined === "string") {
            alive = {};
            const parts = joined.split(",");
            for (let i = 0; i < parts.length; i++) {
              if (parts[i]) alive[parts[i]] = true;
            }
          }
        } catch (e) {
          alive = null;
        }
      }
    }
    for (let i = 0; i < list.length; i++) {
      const it = list[i];
      if (it && it.name) {
        const n = String(it.name);
        const bundled = n === "freekill-core" || n === "standard"
                        || n === "standard_cards" || n === "maneuvering" || n === "test";
        if (alive && !bundled && isEntryEnabled(it) && !alive[n]) continue;
        map[it.name] = it;
      }
    }
    return map;
  }

  function isEntryEnabled(local) {
    if (!local) return false;
    return local.enabled === 1 || local.enabled === "1" || local.enabled === true;
  }

  function catalogByName(name) {
    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && cat[i].name === name) return cat[i];
    }
    return null;
  }

  function enrichPack(p) {
    if (!p) return null;
    const name = typeof p === "string" ? p : p.name;
    if (!name) return null;
    const cat = catalogByName(name);
    if (typeof p === "string") {
      return cat ? Object.assign({}, cat) : { name: name, url: "", hash: "" };
    }
    return cat ? Object.assign({}, cat, p) : Object.assign({}, p);
  }

  // 磁盘侧状态：ready / missing / outdated / disabled
  function packStatus(entry, map) {
    if (!entry || !entry.name) return "missing";
    const m = map || installedMap();
    const local = m[entry.name];
    if (!local) return "missing";
    if (!isEntryEnabled(local)) return "disabled";
    if (entry.hash && local.hash && entry.hash !== local.hash) return "outdated";
    return "ready";
  }

  // 当前会话运行态状态：包含 queued / downloading / downloaded / error
  function effectiveStatus(entry, map) {
    if (!entry || !entry.name) return "missing";
    for (let i = tasks.length - 1; i >= 0; i--) {
      const t = tasks[i];
      if (t.name === entry.name) {
        if (t.status === "downloading" || t.status === "queued" || t.status === "error") {
          return t.status;
        }
        break;
      }
    }
    const disk = packStatus(entry, map);
    if (disk === "ready") {
      if (downloadedNames[entry.name]) {
        return "downloaded";
      }
      // 若扩展已在磁盘启用且版本一致，但当前 Lua VM 启动时尚未加载它，则仍需退出重连生效
      const loaded = _loadedExtensionSet();
      if (loaded && entry.name !== "freekill-core" && !loaded[entry.name]) {
        return "downloaded";
      }
    }
    return disk;
  }

  // 扩展在本次会话是否可用：已加载且本次会话未重新下载过（拿不到加载集时退回磁盘状态）
  function extensionUsableInSession(entry, map, loaded) {
    if (!entry || !entry.name) return false;
    // 本会话内重新下载/更新过的包，VM 里仍是旧内容，与服务端可能不一致
    if (downloadedNames && downloadedNames[entry.name]) return false;
    if (!loaded) {
      // 拿不到本次会话加载集（Lua 不可用）时退回磁盘状态
      return effectiveStatus(entry, map) === "ready";
    }
    // 只有启动时真正加载过的包才算当前可用
    if (!loaded[entry.name]) return false;
    const local = map && map[entry.name];
    // 版本不一致时按不可用处理
    if (local && entry.hash && local.hash && entry.hash !== local.hash) return false;
    return true;
  }

  function statusLabel(st) {
    switch (st) {
      case "missing": return tr("PackSyncStatusMissing");
      case "outdated": return tr("PackSyncStatusOutdated");
      case "disabled": return tr("PackSyncStatusDisabled");
      case "queued": return tr("PackSyncStatusQueued");
      case "downloading": return tr("PackSyncStatusDownloading");
      case "downloaded": return tr("PackSyncStatusDownloaded");
      case "error": return tr("PackSyncStatusError");
      default: return tr("PackSyncStatusReady");
    }
  }

  function statusColor(st) {
    switch (st) {
      case "missing": return "#D93025";
      case "outdated": return "#D97706";
      case "disabled": return "#7C3AED";
      case "queued": return "#2563EB";
      case "downloading": return "#0284C7";
      case "downloaded": return "#0D9488";
      case "error": return "#DC2626";
      default: return "#16A34A";
    }
  }

  function formatContentSummary(entry, multiline) {
    if (!entry) return "";
    const parts = [];

    const modes = Array.isArray(entry.modes) ? entry.modes : [];
    if (modes.length > 0) {
      const names = modes.slice(0, 4).map(m => localizedLabel(m));
      if (modes.length > 4) names.push("…");
      parts.push(tr("PackSyncModesPrefix") + names.join("、"));
    }

    const pkgs = Array.isArray(entry.packages) ? entry.packages : [];
    const generalPkgs = [];
    let generalTotal = 0;
    const cardPkgs = [];
    let cardTotal = 0;
    for (let i = 0; i < pkgs.length; i++) {
      const sp = pkgs[i];
      if (!sp) continue;
      if (sp.type === "general") {
        generalPkgs.push(localizedLabel(sp));
        generalTotal += (sp.generalCount || 0);
      } else if (sp.type === "card") {
        cardPkgs.push(localizedLabel(sp));
        cardTotal += (sp.cardCount || 0);
      }
    }

    if (generalPkgs.length > 0) {
      const shown = generalPkgs.slice(0, 4).join("、") + (generalPkgs.length > 4 ? "…" : "");
      const cnt = generalTotal > 0 ? ("（" + tr("PackSyncGeneralCount").arg(generalTotal) + "）") : "";
      parts.push(tr("PackSyncGeneralsPrefix") + shown + cnt);
    }
    if (cardPkgs.length > 0) {
      const shown = cardPkgs.slice(0, 4).join("、") + (cardPkgs.length > 4 ? "…" : "");
      const cnt = cardTotal > 0 ? ("（" + tr("PackSyncCardCount").arg(cardTotal) + "）") : "";
      parts.push(tr("PackSyncCardsPrefix") + shown + cnt);
    }

    const deps = Array.isArray(entry.deps) ? entry.deps : [];
    const serverDeps = deps.filter(d => d && catalogByName(String(d)) !== null);
    if (serverDeps.length > 0) {
      const depNames = serverDeps.map(d => {
        const dc = catalogByName(String(d));
        return dc ? localizedLabel(dc) : d;
      });
      parts.push(tr("PackSyncDepsPrefix") + depNames.join("、"));
    }

    return parts.join(multiline ? "\n" : " · ");
  }

  function allServerPacksWithStatus() {
    const _rev = revision;
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const res = [];
    for (let i = 0; i < cat.length; i++) {
      const entry = cat[i];
      if (!entry || !entry.name) continue;
      const disk = packStatus(entry, map);
      const st = effectiveStatus(entry, map);
      const title = localizedLabel(entry);
      const summary = formatContentSummary(entry, false);
      const searchParts = [entry.name, title, entry.label || "", entry.labelEn || "", summary];
      if (Array.isArray(entry.modes)) {
        for (let m of entry.modes) searchParts.push(m.name || "", m.label || "", m.labelEn || "");
      }
      if (Array.isArray(entry.packages)) {
        for (let sp of entry.packages) searchParts.push(sp.name || "", sp.label || "", sp.labelEn || "");
      }
      res.push({
        entry: entry,
        name: entry.name,
        title: title,
        url: entry.url || "",
        hash: entry.hash || "",
        diskStatus: disk,
        status: st,
        summary: summary,
        required: !!entry.required,
        isMissingOrOutdated: st !== "ready",
        searchBlob: searchParts.join(" ").toLowerCase(),
      });
    }
    return res;
  }

  // 磁盘上尚未就绪的服务器包（缺失/过旧/禁用）
  function missingServerPacks() {
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const out = [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (e && e.name && packStatus(e, map) !== "ready") {
        out.push(e);
      }
    }
    return out;
  }

  // 当前会话不可用的服务器包（含已下载但尚未重连加载的）
  function unavailableServerPacks() {
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const out = [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (e && e.name && effectiveStatus(e, map) !== "ready") {
        out.push(e);
      }
    }
    return out;
  }

  // 按依赖顺序展开（基础依赖排在前面，如 dr-marvel 排在 dr-marvel-* 之前）
  // 仅保留服务器目录中真实存在（或带有可下载地址）且未隐藏的扩展，忽略服务器上不存在的依赖
  function expandWithDeps(packList) {
    const result = [];
    const visited = {};
    const added = {};
    const builtins = _builtinExtensionSet();
    const hiddenSet = {};
    const hidden = Config.serverHiddenPacks || [];
    for (let i = 0; i < hidden.length; i++) hiddenSet[String(hidden[i])] = true;
    const hasCatalog = Config.serverPackSyncSupported
      && Array.isArray(Config.serverPackCatalog) && Config.serverPackCatalog.length > 0;

    function visit(item) {
      const enriched = enrichPack(item);
      if (!enriched || !enriched.name) return;
      if (visited[enriched.name]) return;
      visited[enriched.name] = true;

      if (hiddenSet[enriched.name]) return;
      if (hasCatalog && !catalogByName(enriched.name) && (!enriched.url || enriched.url === "")) {
        return;
      }

      const deps = Array.isArray(enriched.deps) ? enriched.deps : [];
      for (let i = 0; i < deps.length; i++) {
        const depName = deps[i] ? String(deps[i]) : "";
        if (!depName || builtins[depName] || hiddenSet[depName]) continue;
        const depCat = catalogByName(depName);
        if (depCat) visit(depCat);
      }
      if (!added[enriched.name]) {
        added[enriched.name] = true;
        result.push(enriched);
      }
    }

    const list = Array.isArray(packList) ? packList : [];
    for (let i = 0; i < list.length; i++) {
      visit(list[i]);
    }
    return result;
  }

  function resolveGameModeName(modeId) {
    if (!modeId) return "";
    const tr = Lua.tr(modeId);
    if (tr && tr !== modeId) return tr;
    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      const modes = cat[i] && cat[i].modes;
      if (!Array.isArray(modes)) continue;
      for (let j = 0; j < modes.length; j++) {
        if (modes[j] && modes[j].name === modeId) {
          return localizedLabel(modes[j]) || modeId;
        }
      }
    }
    return modeId;
  }

  // 计算某独立桌游归属的所有扩展包（含直接声明及通过 deps 依赖它的 DLC）
  function boardGameExts(bgName) {
    if (!bgName || bgName === "lunarltk") return [];
    const cat = Config.serverPackCatalog || [];
    const owned = {};

    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name) continue;
      const bgs = Array.isArray(e.boardGames) ? e.boardGames : [];
      if (bgs.includes(bgName)) {
        owned[e.name] = true;
      }
      const modes = Array.isArray(e.modes) ? e.modes : [];
      for (let j = 0; j < modes.length; j++) {
        if (modes[j] && modes[j].gameName === bgName) {
          owned[e.name] = true;
        }
      }
    }

    let changed = true;
    while (changed) {
      changed = false;
      for (let i = 0; i < cat.length; i++) {
        const e = cat[i];
        if (!e || !e.name || owned[e.name]) continue;
        const deps = Array.isArray(e.deps) ? e.deps : [];
        for (let j = 0; j < deps.length; j++) {
          if (owned[deps[j]]) {
            owned[e.name] = true;
            changed = true;
            break;
          }
        }
      }
    }

    const res = [];
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && owned[cat[i].name]) res.push(cat[i]);
    }
    return res;
  }

  function findModeCatalogInfo(modeId) {
    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      const modes = e && Array.isArray(e.modes) ? e.modes : [];
      for (let j = 0; j < modes.length; j++) {
        if (modes[j] && modes[j].name === modeId) {
          return { entry: e, mode: modes[j] };
        }
      }
    }
    return null;
  }

  function requiredPacksForMode(modeId) {
    if (!Config.serverPackSyncSupported) return [];
    const cat = Config.serverPackCatalog || [];
    const base = [];
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && cat[i].required) base.push(cat[i]);
    }
    const info = findModeCatalogInfo(modeId);
    if (info) {
      base.push(info.entry);
      // 独立桌游只需要模式所属扩展及其依赖（即基础包），
      // 不再连带要求该桌游的全部 DLC / 补充包，避免下载全家桶。
    }
    return expandWithDeps(base);
  }

  function missingPacksForMode(modeId) {
    if (!Config.serverPackSyncSupported) return [];
    const req = requiredPacksForMode(modeId);
    const map = installedMap();
    return req.filter(e => e && e.name && catalogByName(e.name) !== null && effectiveStatus(e, map) !== "ready");
  }

  // 与服务端 PackMan::packPlanForRoom 保持一致的房间资源计划：
  //   mandatory —— 缺了就开不了局（服务器 requiredPacks、模式所属扩展及其依赖）
  //   optional  —— 房间会启用、但本机缺失时自动加入禁用表（桌游 DLC、三国杀额外扩展）
  function requiredPacksForRoom(gameMode, disabledPack) {
    if (!Config.serverPackSyncSupported) {
      return { mandatory: [], optional: [], required: [], hasCardIdAlignmentExtra: false,
               cardIdAlignmentExtraNames: [], cardIdAlignmentTriggerNames: [],
               enabledCardPackNames: [], maxCardOrder: -1, boardGameName: null };
    }
    const cat = Config.serverPackCatalog || [];
    const disabledSet = {};
    const dp = Array.isArray(disabledPack) ? disabledPack : [];
    for (let i = 0; i < dp.length; i++) disabledSet[dp[i]] = true;
    const hidden = Config.serverHiddenPacks || [];
    for (let i = 0; i < hidden.length; i++) disabledSet[hidden[i]] = true;

    const mandatory = {};
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && cat[i].required) mandatory[cat[i].name] = true;
    }

    const modeInfo = findModeCatalogInfo(gameMode);
    let bgName = null;
    if (modeInfo) {
      mandatory[modeInfo.entry.name] = true;
      bgName = modeInfo.mode.gameName || "lunarltk";
    } else if (gameMode && typeof Lua !== "undefined" && Lua.fn) {
      try {
        const localBg = Lua.fn(`function(m)
          local gm = Fk.game_modes and Fk.game_modes[m]
          if gm then
            if gm.game_name and gm.game_name ~= "" then return gm.game_name end
            return "lunarltk"
          end
          local bg = Fk:getBoardGame(m)
          if bg and bg.name and bg.name ~= "lunarltk" then return bg.name end
          return nil
        end`)(gameMode);
        if (localBg) bgName = localBg;
      } catch (e) {}
    }

    const optional = {};
    const enabledCardPackNames = [];
    let maxCardOrder = -1;

    if (bgName === null) {
      // 无法判定桌游（模式不在服务器目录、本地也没有）时只要求默认必需包与模式所属扩展，
      // 不能按三国杀全集兜底，否则会把独立桌游误报成缺一堆三国杀包
    } else if (bgName !== "lunarltk") {
      // 独立桌游：模式所属扩展 + 依赖是强制项；其余 DLC 全部可选，缺失自动禁用
      const bgList = boardGameExts(bgName);
      for (let i = 0; i < bgList.length; i++) {
        const e = bgList[i];
        if (!e || !e.name) continue;
        if (disabledSet[e.name] || mandatory[e.name]) continue;
        optional[e.name] = true;
      }
    } else {
      // 三国杀：非本桌游外的扩展均为可选，缺失时建房自动禁用，只装基础包也能进房
      const otherBgNames = {};
      for (let i = 0; i < cat.length; i++) {
        const e = cat[i];
        if (!e) continue;
        const bgs = Array.isArray(e.boardGames) ? e.boardGames : [];
        for (let b of bgs) {
          if (b && b !== "lunarltk") otherBgNames[b] = true;
        }
        const modes = Array.isArray(e.modes) ? e.modes : [];
        for (let m of modes) {
          if (m && m.gameName && m.gameName !== "lunarltk") otherBgNames[m.gameName] = true;
        }
      }
      const otherBgExts = {};
      for (let bn in otherBgNames) {
        const exts = boardGameExts(bn);
        for (let x of exts) otherBgExts[x.name] = true;
      }

      for (let i = 0; i < cat.length; i++) {
        const e = cat[i];
        if (!e || !e.name) continue;
        if (otherBgExts[e.name]) continue;
        if (disabledSet[e.name]) continue;

        const pkgs = Array.isArray(e.packages) ? e.packages : [];
        let hasEnabledGeneral = false;
        let hasEnabledCard = false;
        let hasAnySubPkg = pkgs.length > 0;
        let allSubDisabled = hasAnySubPkg;

        for (let j = 0; j < pkgs.length; j++) {
          const sp = pkgs[j];
          if (!sp || !sp.name) continue;
          const spDisabled = !!disabledSet[sp.name];
          if (!spDisabled) {
            allSubDisabled = false;
            if (sp.type === "general") hasEnabledGeneral = true;
            else if (sp.type === "card") hasEnabledCard = true;
          }
        }

        if (hasEnabledGeneral || hasEnabledCard) {
          optional[e.name] = true;
          if (hasEnabledCard && e.hasCardPack
              && typeof e.cardPackOrder === "number" && e.cardPackOrder >= 0) {
            if (e.cardPackOrder > maxCardOrder) maxCardOrder = e.cardPackOrder;
            enabledCardPackNames.push(e.name);
          }
        } else if (e.hasGlobalSkills && !(hasAnySubPkg && allSubDisabled)) {
          optional[e.name] = true;
        }
      }
    }

    const mandatoryList = [];
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && mandatory[cat[i].name]) mandatoryList.push(cat[i]);
    }
    // 强制项的依赖同样是强制项
    const mandatoryExpanded = expandWithDeps(mandatoryList);
    const mandatoryNames = {};
    for (let i = 0; i < mandatoryExpanded.length; i++) {
      if (mandatoryExpanded[i] && mandatoryExpanded[i].name) {
        mandatoryNames[mandatoryExpanded[i].name] = true;
      }
    }

    const optionalList = [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name) continue;
      if (!optional[e.name] || mandatoryNames[e.name]) continue;
      optionalList.push(e);
    }

    // required：与服务端 PackMan::requiredPacksForRoom 完全一致的“房间必需集合”，
    // 房内所有人都必须具备。房主建房的自动禁用已经体现在 disabledPack 里；
    // 非房主/旁观者则要按房间实际启用的集合去补齐，所以这里必须包含可选项。
    const requiredNames = {};
    for (let i = 0; i < mandatoryExpanded.length; i++) {
      if (mandatoryExpanded[i] && mandatoryExpanded[i].name) requiredNames[mandatoryExpanded[i].name] = true;
    }
    for (let i = 0; i < optionalList.length; i++) {
      if (optionalList[i] && optionalList[i].name) requiredNames[optionalList[i].name] = true;
    }

    // LunarLTK 卡牌编号对齐：房间启用了序号 K 的卡牌扩展时，0..K 的卡牌扩展也必须存在
    let hasCardIdAlignmentExtra = false;
    const cardIdAlignmentExtraNames = [];
    const cardIdAlignmentTriggerNames = [];
    if (maxCardOrder >= 0) {
      let firstExtraOrder = -1;
      for (let i = 0; i < cat.length; i++) {
        const e = cat[i];
        if (!e || !e.name || !e.hasCardPack) continue;
        if (typeof e.cardPackOrder !== "number" || e.cardPackOrder < 0) continue;
        if (e.cardPackOrder > maxCardOrder) continue;
        if (disabledSet[e.name]) continue;
        if (!requiredNames[e.name]) {
          requiredNames[e.name] = true;
          hasCardIdAlignmentExtra = true;
          cardIdAlignmentExtraNames.push(e.name);
          if (firstExtraOrder < 0 || e.cardPackOrder < firstExtraOrder) {
            firstExtraOrder = e.cardPackOrder;
          }
        }
      }
      // 触发前置卡牌对齐的后续卡牌扩展：房间中已启用且序号晚于第一个缺失前置包
      if (firstExtraOrder >= 0) {
        for (let i = 0; i < enabledCardPackNames.length; i++) {
          const name = enabledCardPackNames[i];
          if (!name || cardIdAlignmentExtraNames.includes(name)) continue;
          const en = catalogByName(name);
          if (!en || typeof en.cardPackOrder !== "number") continue;
          if (en.cardPackOrder > firstExtraOrder) cardIdAlignmentTriggerNames.push(name);
        }
      }
    }

    const requiredList = [];
    for (let i = 0; i < cat.length; i++) {
      if (cat[i] && requiredNames[cat[i].name]) requiredList.push(cat[i]);
    }

    return {
      mandatory: mandatoryExpanded,
      optional: optionalList,
      required: expandWithDeps(requiredList),
      hasCardIdAlignmentExtra: hasCardIdAlignmentExtra,
      cardIdAlignmentExtraNames: cardIdAlignmentExtraNames,
      cardIdAlignmentTriggerNames: cardIdAlignmentTriggerNames,
      enabledCardPackNames: enabledCardPackNames,
      maxCardOrder: maxCardOrder,
      boardGameName: bgName,
    };
  }

  // 本机已下载（数据库中启用）的扩展，在服务器目录里声明的依赖若未下载则报告。
  // 依赖只从服务器目录里找：服务器没有（或隐藏/内置/无下载地址）的依赖绝不视为缺失依赖。
  function missingInstalledDependencies() {
    if (!Config.serverPackSyncSupported) return [];
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const builtins = _builtinExtensionSet();
    const hidden = Config.serverHiddenPacks || [];
    const hiddenSet = {};
    for (let i = 0; i < hidden.length; i++) hiddenSet[String(hidden[i])] = true;

    const out = [];
    const seen = {};
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name || hiddenSet[e.name]) continue;
      const local = map[e.name];
      if (!local || !isEntryEnabled(local)) continue;

      const deps = Array.isArray(e.deps) ? e.deps : [];
      for (let j = 0; j < deps.length; j++) {
        const dep = deps[j] ? String(deps[j]) : "";
        if (!dep || builtins[dep] || hiddenSet[dep] || seen[dep]) continue;
        const depEntry = catalogByName(dep);
        if (!depEntry || !depEntry.url) continue; // 服务器未提供或不可下载，不视为缺失依赖
        if (map[dep]) continue;                   // 依赖已下载
        seen[dep] = true;
        out.push(depEntry);
      }
    }
    return out;
  }

  // 按房间实际启用的卡牌扩展，判断缺失包中哪些是前置卡牌包，并找出触发它们的后续卡牌包
  function classifyCardPrerequisitePacks(packList, plan) {
    const items = Array.isArray(packList) ? packList : [];
    const enabledCardEntries = [];
    const enabledNames = plan && Array.isArray(plan.enabledCardPackNames)
      ? plan.enabledCardPackNames : [];
    for (let i = 0; i < enabledNames.length; i++) {
      const en = catalogByName(String(enabledNames[i]));
      if (en && typeof en.cardPackOrder === "number" && en.cardPackOrder >= 0) {
        enabledCardEntries.push(en);
      }
    }
    const alignPacks = [];
    const otherPacks = [];
    const triggerPacks = [];
    const triggerSeen = {};
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const meta = (item && item.name) ? (catalogByName(String(item.name)) || item) : item;
      let isPrereq = false;
      if (meta && meta.hasCardPack && typeof meta.cardPackOrder === "number" && meta.cardPackOrder >= 0) {
        for (let j = 0; j < enabledCardEntries.length; j++) {
          const en = enabledCardEntries[j];
          if (en && en.name !== meta.name && en.cardPackOrder > meta.cardPackOrder) {
            isPrereq = true;
            if (!triggerSeen[en.name]) {
              triggerSeen[en.name] = true;
              triggerPacks.push(en);
            }
          }
        }
      }
      if (isPrereq) alignPacks.push(item);
      else otherPacks.push(item);
    }
    return {
      alignPacks: alignPacks,
      otherPacks: otherPacks,
      triggerPacks: triggerPacks,
      orderedPacks: alignPacks.concat(otherPacks),
      hasAlignment: alignPacks.length > 0,
    };
  }

  // 房间必需集合中本机缺失的部分。
  // 房主建房时已把缺失的可选扩展写进 disabledPack，因此这里通常只剩强制项；
  // 非房主与旁观者则要按房间实际启用的集合补齐，缺什么就显示什么。
  // 另外补上本机已下载扩展自身缺失的依赖，避免扩展加载不完整导致技能缺失。
  function missingPacksForRoom(gameMode, disabledPack) {
    if (!Config.serverPackSyncSupported) {
      return { packs: [], hasCardIdAlignmentExtra: false, cardIdAlignmentPacks: [],
               cardIdAlignmentTriggerPacks: [] };
    }
    const req = requiredPacksForRoom(gameMode, disabledPack);
    const map = installedMap();
    // 按本次会话实际加载集判断，避免数据库记录缺失时误报缺包
    const loaded = _loadedExtensionSet();
    const missing = req.required.filter(
      e => e && e.name && catalogByName(e.name) !== null && !extensionUsableInSession(e, map, loaded)
    );
    const extra = missingInstalledDependencies();

    const merged = [];
    const seen = {};
    const all = missing.concat(extra);
    for (let i = 0; i < all.length; i++) {
      const e = all[i];
      if (e && e.name && !seen[e.name]) {
        seen[e.name] = true;
        merged.push(e);
      }
    }

    // 区分“为后续卡牌编号对齐而必需的前置卡牌包”与其它缺失包，提示时优先说明前置包
    const classified = classifyCardPrerequisitePacks(merged, req);
    return {
      packs: classified.orderedPacks,
      hasCardIdAlignmentExtra: classified.hasAlignment,
      cardIdAlignmentPacks: classified.alignPacks,
      cardIdAlignmentTriggerPacks: classified.triggerPacks,
    };
  }

  // 开局闸门只看强制项：服务端 requiredPacks、模式所属扩展及其硬依赖。
  // 房间 disabledPack（含禁将方案）不代表包本身缺失/需要卸载，不能用来反推启用集合，
  // 否则会把房主/玩家本地明明装了的扩展误判为未安装而拦住开局。
  function missingMandatoryPacks(gameMode) {
    if (!Config.serverPackSyncSupported) return [];
    const plan = requiredPacksForRoom(gameMode, []);
    const map = installedMap();
    const loaded = _loadedExtensionSet();
    return plan.mandatory.filter(
      e => e && e.name && catalogByName(e.name) !== null && !extensionUsableInSession(e, map, loaded)
    );
  }

  // 本次会话已加载、但服务器目录未提供的非内置卡牌扩展。
  // card.id 在加载期连续分配，多余的卡牌包会让之后加载的卡牌包 id 整体后移，
  // 与服务端不一致；需要退出游戏重连（届时停用已生效）后再开局。
  function loadedUnlistedCardPacks() {
    if (!Config.serverPackSyncSupported) return [];
    if (typeof Lua === "undefined" || typeof Lua.fn !== "function") return [];
    const catalogExts = [];
    const catalogPkgs = [];
    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name) continue;
      catalogExts.push(String(e.name));
      // 服务器目录里声明过的小包同样视为“服务器已提供”。
      // 只靠 Fk.pkg2ext 会漏掉“由其它包内部安装”的卡牌包（pkg2ext 只登记 init.lua 返回的包），
      // 导致服务器明明提供了该扩展，客户端却把它当成未提供的卡牌扩展而拦住开局。
      const sps = Array.isArray(e.packages) ? e.packages : [];
      for (let j = 0; j < sps.length; j++) {
        if (sps[j] && sps[j].name) catalogPkgs.push(String(sps[j].name));
      }
    }
    const hidden = (Config.serverHiddenPacks || []).map(String).join(",");
    try {
      const csv = Lua.fn(`function(catalogCsv, pkgCsv, hiddenCsv)
        local builtinExts = { "standard", "standard_cards", "maneuvering", "test", "freekill-core" }
        local allowedExt, allowedPkg = {}, {}
        for _, e in ipairs(builtinExts) do
          allowedExt[e] = true
          for _, pk in ipairs(Fk.extensions[e] or {}) do allowedPkg[pk] = true end
        end
        for n in string.gmatch(catalogCsv, "[^,]+") do allowedExt[n] = true end
        for n in string.gmatch(pkgCsv, "[^,]+") do allowedPkg[n] = true end
        for n in string.gmatch(hiddenCsv, "[^,]+") do allowedExt[n] = true end
        local out = {}
        for _, pk in ipairs(Fk.package_names or {}) do
          local p = Fk.packages and Fk.packages[pk]
          if p and p.type == 2 and p.cards and #p.cards > 0 and not allowedPkg[pk] then
            local ext = (Fk.pkg2ext and Fk.pkg2ext[pk]) or pk
            -- pkg2ext 缺失时退回到包自己声明的 extensionName，再退回包名
            if ext == pk and type(p.extensionName) == "string" and p.extensionName ~= "" then
              ext = p.extensionName
            end
            if not allowedExt[ext] then out[#out + 1] = pk end
          end
        end
        return table.concat(out, ",")
      end`)(catalogExts.join(","), catalogPkgs.join(","), hidden);
      if (typeof csv !== "string" || csv === "") return [];
      return csv.split(",").filter(n => n.length > 0);
    } catch (e) {
      return [];
    }
  }

  // 房间会用到扩展卡牌包，而本机本次会话多加载了服务器没有的卡牌包时，卡牌编号可能错位。
  function hasUnlistedCardPackRisk(gameMode, disabledPack) {
    if (!Config.serverPackSyncSupported) return false;
    const plan = requiredPacksForRoom(gameMode, Array.isArray(disabledPack) ? disabledPack : []);
    if (!plan) return false;
    const usesCardPack =
      (typeof plan.maxCardOrder === "number" && plan.maxCardOrder >= 0)
      || (plan.boardGameName && plan.boardGameName !== "lunarltk"
          && Array.isArray(plan.required)
          && plan.required.some(e => e && e.hasCardPack === true));
    if (!usesCardPack) return false;
    return loadedUnlistedCardPacks().length > 0;
  }

  // 自动停用后续卡牌包时提示原因
  function notifyCardAlignDisabled(blocked, disabledNames, map) {
    if (!blocked || !blocked.name || !disabledNames || disabledNames.length === 0) return;
    const shown = disabledNames.join(", ");
    const title = localizedLabel(blocked) || String(blocked.name);
    const local = map ? map[blocked.name] : null;
    let key = "PackSyncCardAlignDisabledMissing";
    if (local && isEntryEnabled(local)) {
      key = (blocked.hash && local.hash && blocked.hash !== local.hash)
        ? "PackSyncCardAlignDisabledOutdated"
        : "PackSyncCardAlignDisabledReconnect";
    } else if (local) {
      key = "PackSyncCardAlignDisabledDisabled";
    }
    try {
      App.showToast(tr(key).arg(title).arg(shown));
    } catch (e) {}
  }

  // 创建/修改房间时自动加入禁用表的扩展包：
  // 服务器有、但本机缺失的“可选”扩展（桌游 DLC / 三国杀额外扩展）及其子包。
  // 强制项（模式所属扩展、依赖、requiredPacks）不在此列，缺失时改为提示下载。
  // existingDisabled：玩家自己的禁包方案 + 服务器隐藏包，用于卡牌编号对齐判断。
  function collectAutoDisabledPacks(gameMode, existingDisabled) {
    if (!Config.serverPackSyncSupported) return [];
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    // 房间可用性以本次会话实际加载的扩展为准
    const loadedExts = _loadedExtensionSet();
    const out = [];
    const seen = {};

    function add(name) {
      if (name && !seen[name]) {
        seen[name] = true;
        out.push(name);
      }
    }

    const preDisabled = {};
    const ed = Array.isArray(existingDisabled) ? existingDisabled : [];
    for (let i = 0; i < ed.length; i++) {
      if (ed[i]) preDisabled[ed[i]] = true;
    }
    const hidden = Config.serverHiddenPacks || [];
    for (let i = 0; i < hidden.length; i++) {
      if (hidden[i]) preDisabled[hidden[i]] = true;
    }

    const plan = requiredPacksForRoom(gameMode, []);
    const mandatoryNames = {};
    for (let i = 0; i < plan.mandatory.length; i++) {
      const e = plan.mandatory[i];
      if (e && e.name) mandatoryNames[e.name] = true;
    }

    // 该扩展的卡牌子包在房间里是否实际处于启用状态（玩家禁包方案已禁用的无需再自动禁用/提示）
    function isCardPackEnabledInRoom(e) {
      if (!e || !e.name || preDisabled[e.name]) return false;
      const pkgs = Array.isArray(e.packages) ? e.packages : [];
      let hasCardMeta = false;
      for (let j = 0; j < pkgs.length; j++) {
        const sp = pkgs[j];
        if (sp && sp.name && sp.type === "card") {
          hasCardMeta = true;
          if (!preDisabled[sp.name]) return true;
        }
      }
      return !hasCardMeta;
    }

    // 1) 缺失的可选扩展：禁用扩展本身及其全部子包
    const disabledExts = {};
    function disableExt(e) {
      if (!e || !e.name || disabledExts[e.name]) return;
      disabledExts[e.name] = true;
      add(e.name);
      const pkgs = Array.isArray(e.packages) ? e.packages : [];
      for (let j = 0; j < pkgs.length; j++) {
        if (pkgs[j] && pkgs[j].name) add(pkgs[j].name);
      }
    }

    // 只禁用卡牌子包；返回加入的包名供提示使用
    function disableExtCardPacks(e) {
      if (!e || !e.name || disabledExts[e.name] || preDisabled[e.name]) return [];
      const pkgs = Array.isArray(e.packages) ? e.packages : [];
      const added = [];
      let hasCardMeta = false;
      for (let j = 0; j < pkgs.length; j++) {
        const sp = pkgs[j];
        if (sp && sp.name && sp.type === "card") {
          hasCardMeta = true;
          if (preDisabled[sp.name]) continue;
          add(sp.name);
          added.push(String(sp.name));
        }
      }
      // 元数据里拿不到卡牌子包时退回整扩展禁用，保证 card.id 仍然对齐
      if (!hasCardMeta) {
        disableExt(e);
        added.push(String(e.name));
      }
      return added;
    }

    for (let i = 0; i < plan.optional.length; i++) {
      const e = plan.optional[i];
      if (!e || !e.name || mandatoryNames[e.name]) continue;
      if (extensionUsableInSession(e, map, loadedExts)) continue;
      disableExt(e);
    }

    // 2) 兜底：服务器有但本次会话未加载、又非强制项的扩展一律禁用
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name) continue;
      if (mandatoryNames[e.name]) continue;
      if (preDisabled[e.name]) continue;
      if (extensionUsableInSession(e, map, loadedExts)) continue;
      disableExt(e);
    }

    // 3) 卡牌编号对齐：本次会话不可用的卡牌包之后，序号更大的卡牌包一并禁用
    const ordered = [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name || !e.hasCardPack) continue;
      if (typeof e.cardPackOrder !== "number" || e.cardPackOrder < 0) continue;
      const bgs = Array.isArray(e.boardGames) ? e.boardGames : [];
      if (bgs.some(b => b && b !== "lunarltk")) continue;
      const modes = Array.isArray(e.modes) ? e.modes : [];
      if (modes.some(m => m && m.gameName && m.gameName !== "lunarltk")) continue;
      ordered.push({ order: e.cardPackOrder, entry: e });
    }
    ordered.sort((a, b) => a.order - b.order);

    let maxKeptOrder = -1;
    let blockedBy = null;
    for (let i = 0; i < ordered.length; i++) {
      const e = ordered[i].entry;
      if (!extensionUsableInSession(e, map, loadedExts)) {
        blockedBy = e;
        break;
      }
      maxKeptOrder = ordered[i].order;
    }
    const alignDisabled = [];
    for (let i = 0; i < ordered.length; i++) {
      if (ordered[i].order <= maxKeptOrder) continue;
      const e = ordered[i].entry;
      // 强制项保持启用，交由缺失包提示补齐前置卡牌包；不能自动禁用强制卡牌包
      if (mandatoryNames[e.name]) continue;
      // 房间本身未启用该卡牌包时，不需要自动禁用，也不应提示
      if (!isCardPackEnabledInRoom(e)) continue;
      const names = disableExtCardPacks(e);
      for (let j = 0; j < names.length; j++) {
        if (!alignDisabled.includes(names[j])) alignDisabled.push(names[j]);
      }
    }
    if (blockedBy && alignDisabled.length > 0) {
      notifyCardAlignDisabled(blockedBy, alignDisabled, map);
    }
    // 只记录玩家本地已启用、且未被玩家禁包方案预先禁用的包
    const noteworthy = out.filter(n => {
      if (preDisabled[n]) return false;
      if (map[n] && isEntryEnabled(map[n])) return true;
      const owner = cat.find(e => e && Array.isArray(e.packages)
        && e.packages.some(sp => sp && sp.name === n));
      return !!(owner && map[owner.name] && isEntryEnabled(map[owner.name]));
    });
    if (noteworthy.length > 0) {
      console.warn("[PackSync] 房间自动禁用扩展包：", formatPackNamesForLog(noteworthy));
    }

    return out;
  }

  // 兼容旧调用点：三国杀房间的自动禁用表
  function collectMissingDisabledPacksForLunarLtk() {
    return collectAutoDisabledPacks(null);
  }

  // 扩展的所有子包都被禁用时，把扩展名本身也加入禁用表。
  // 服务端和缺失提示按扩展名判断，否则会继续要求这个其实用不到的扩展。
  function expandFullyDisabledExtensions(disabledPack) {
    const out = Array.isArray(disabledPack) ? disabledPack.slice() : [];
    if (!Config.serverPackSyncSupported)
      return out;

    const dp = {};
    for (let i = 0; i < out.length; i++) dp[out[i]] = true;

    const cat = Config.serverPackCatalog || [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name || dp[e.name]) continue;
      const pkgs = Array.isArray(e.packages) ? e.packages : [];
      if (pkgs.length === 0) continue;

      let anyEnabled = false;
      for (let j = 0; j < pkgs.length; j++) {
        const sp = pkgs[j];
        if (sp && sp.name && !dp[sp.name]) {
          anyEnabled = true;
          break;
        }
      }
      if (anyEnabled) continue;

      out.push(e.name);
      dp[e.name] = true;
    }
    return out;
  }

  // 列出服务器有但当前未安装的模式（供 GameModeSelectPage 展示）
  function missingModes(loadedModeSet) {
    if (!Config.serverPackSyncSupported) return [];
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const out = [];
    const seen = {};
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name) continue;
      const modes = Array.isArray(e.modes) ? e.modes : [];
      for (let j = 0; j < modes.length; j++) {
        const m = modes[j];
        if (!m || !m.name || seen[m.name]) continue;
        if (loadedModeSet && loadedModeSet[m.name]) continue;
        if (!loadedModeSet && effectiveStatus(e, map) === "ready") continue;
        seen[m.name] = true;
        const bgName = m.gameName || "lunarltk";
        out.push({
          id: m.name,
          title: localizedLabel(m),
          gameName: bgName,
          isBoardGame: bgName !== "lunarltk",
          minPlayer: m.minPlayer || 1,
          maxPlayer: m.maxPlayer || 10,
          playerNums: Array.isArray(m.playerNums) && m.playerNums.length > 0 ? m.playerNums : null,
          extName: e.name,
          extTitle: localizedLabel(e),
          entry: e,
        });
      }
    }
    return out;
  }

  function missingGeneralExtensions() {
    if (!Config.serverPackSyncSupported) return [];
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const hidden = Config.serverHiddenPacks || [];
    const out = [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name || hidden.includes(e.name)) continue;
      if (effectiveStatus(e, map) === "ready") continue;
      const pkgs = Array.isArray(e.packages) ? e.packages : [];
      const genPkgs = pkgs.filter(sp => sp && sp.type === "general" && !hidden.includes(sp.name));
      if (genPkgs.length > 0) {
        let total = 0;
        for (let sp of genPkgs) total += (sp.generalCount || 0);
        out.push({
          entry: e,
          name: e.name,
          title: localizedLabel(e),
          status: effectiveStatus(e, map),
          subPacks: genPkgs.map(sp => localizedLabel(sp)),
          count: total,
        });
      }
    }
    return out;
  }

  function missingCardExtensions() {
    if (!Config.serverPackSyncSupported) return [];
    const cat = Config.serverPackCatalog || [];
    const map = installedMap();
    const hidden = Config.serverHiddenPacks || [];
    const out = [];
    for (let i = 0; i < cat.length; i++) {
      const e = cat[i];
      if (!e || !e.name || hidden.includes(e.name)) continue;
      if (effectiveStatus(e, map) === "ready") continue;
      const pkgs = Array.isArray(e.packages) ? e.packages : [];
      const cardPkgs = pkgs.filter(sp => sp && sp.type === "card" && !hidden.includes(sp.name));
      if (cardPkgs.length > 0) {
        let total = 0;
        for (let sp of cardPkgs) total += (sp.cardCount || 0);
        out.push({
          entry: e,
          name: e.name,
          title: localizedLabel(e),
          status: effectiveStatus(e, map),
          subPacks: cardPkgs.map(sp => localizedLabel(sp)),
          count: total,
        });
      }
    }
    return out;
  }

  function promptMissingPacks(info) {
    if (!info) return;
    const rawPacks = normalizeData(info.packs || []);
    let expanded = expandWithDeps(Array.isArray(rawPacks) ? rawPacks : []);
    if (expanded.length === 0) return;
    const alignRaw = normalizeData(info.cardIdAlignmentPacks || []);
    let alignList = Array.isArray(alignRaw) ? alignRaw : [];
    const triggerRaw = normalizeData(info.cardIdAlignmentTriggerPacks || []);
    let triggerList = Array.isArray(triggerRaw) ? triggerRaw : [];

    // 服务端 MissingPacks（如 start_game）或本地开局闸门只传了缺失包，
    // 这里结合当前房间设置补全“前置卡牌包 / 后续卡牌包”的说明信息。
    const reason = info.reason || "";
    if (alignList.length === 0 && triggerList.length === 0 && info.gameMode
        && reason !== "create_room" && reason !== "select_mode") {
      const roomData = (roomSettings && roomSettings.gameMode === info.gameMode)
        ? roomSettings
        : (typeof Lua !== "undefined" && Lua.client ? Lua.client.settings : null);
      if (roomData && roomData.gameMode === info.gameMode) {
        const disabledPack = normalizeDisabledPack(roomData.disabledPack);
        const plan = requiredPacksForRoom(info.gameMode, disabledPack);
        const classified = classifyCardPrerequisitePacks(expanded, plan);
        if (classified.hasAlignment) {
          alignList = classified.alignPacks;
          triggerList = classified.triggerPacks;
          expanded = classified.orderedPacks;
        }
      }
    }

    const alignNames = {};
    for (let i = 0; i < alignList.length; i++) {
      if (alignList[i] && alignList[i].name) alignNames[String(alignList[i].name)] = true;
    }
    const alignExpanded = expanded.filter(e => e && alignNames[e.name]);
    missingPacksPromptRequested({
      roomId: info.roomId || 0,
      gameMode: info.gameMode || "",
      reason: reason,
      hasCardIdAlignmentExtra: !!info.hasCardIdAlignmentExtra || alignExpanded.length > 0,
      cardIdAlignmentPacks: alignExpanded.length > 0 ? alignExpanded : alignList,
      cardIdAlignmentTriggerPacks: triggerList,
      packs: expanded,
    });
  }

  function _recomputeCounts() {
    let done = 0;
    let err = 0;
    for (let i = 0; i < tasks.length; i++) {
      if (tasks[i].status === "done") done++;
      else if (tasks[i].status === "error") err++;
    }
    completedCount = done;
    errorCount = err;
  }

  function _classifyError(msg) {
    const s = String(msg || "");
    if (/Workspace is dirty/i.test(s)) {
      return { msg: tr("PackSyncErrDirty"), canRemove: true };
    }
    if (/exists and is not an empty directory/i.test(s)) {
      return { msg: tr("PackSyncErrNotEmpty"), canRemove: true };
    }
    if (/no such file or directory/i.test(s)) {
      return { msg: tr("PackSyncErrNoFile"), canRemove: true };
    }
    if (/authentication required/i.test(s) || /authentiation required/i.test(s)) {
      return { msg: tr("PackSyncErrAuth"), canRemove: false };
    }
    if (/no match for id/i.test(s)) {
      return { msg: tr("PackSyncErrNoCommit"), canRemove: false };
    }
    if (/http/i.test(s) || /failed to resolve/i.test(s) || /timed out/i.test(s)) {
      return { msg: tr("PackSyncErrNetwork"), canRemove: false };
    }
    return { msg: "", canRemove: false };
  }

  // 加入后台增量下载队列（不打断大厅/房间操作）
  function enqueueDownload(packList, opts) {
    opts = opts || {};
    const expanded = expandWithDeps(packList || []);
    if (expanded.length === 0) return;

    const map = installedMap();
    const toDownload = [];
    let enabledOnlyCount = 0;

    for (let i = 0; i < expanded.length; i++) {
      const e = expanded[i];
      if (!e || !e.name) continue;
      const disk = packStatus(e, map);
      if (!opts.force && disk === "ready") {
        // 磁盘上已完整但本会话尚未加载
        if (downloadedNames[e.name]) pendingReconnect = true;
        continue;
      }
      if (!opts.force && disk === "disabled") {
        const local = map[e.name];
        const hashMatches = !e.hash || !local || !local.hash || e.hash === local.hash;
        if (hashMatches) {
          // 本地已有且 hash 一致，只需启用，无需走网络拉取
          Pacman.enablePack(e.name);
          const nextDn = Object.assign({}, downloadedNames);
          nextDn[e.name] = true;
          downloadedNames = nextDn;
          pendingReconnect = true;
          barDismissed = false;
          enabledOnlyCount++;
          continue;
        }
        // 本地虽已禁用但版本不一致：交由 loadSummary 顺带启用并更新到目标 hash
      }
      // 跳过已在队列/下载中的重复项
      const alreadyActive = tasks.some(t => t.name === e.name && (t.status === "queued" || t.status === "downloading"));
      if (alreadyActive) continue;
      toDownload.push(e);
    }

    if (enabledOnlyCount > 0) {
      Mediator.notify(null, "RefreshPackageList", "");
    }

    if (toDownload.length === 0) {
      if (enabledOnlyCount > 0 && !opts.silent) {
        App.showToast(tr("PackSyncEnabledToast"));
      }
      revision++;
      return;
    }

    // 清理同一包之前的错误任务条目，替换为新排队项
    const nextTasks = tasks.filter(t => !(t.status === "error" && toDownload.some(e => e.name === t.name)));
    for (let i = 0; i < toDownload.length; i++) {
      const e = toDownload[i];
      const local = map[e.name];
      nextTasks.push({
        name: e.name,
        url: e.url || "",
        hash: e.hash || "",
        title: localizedLabel(e),
        summary: formatContentSummary(e, false),
        oldHash: local ? (local.hash || "") : "",
        status: "queued",
        progressText: "",
        errorMsg: "",
        repairMsg: "",
        canRemoveRepair: false,
      });
    }
    tasks = nextTasks;
    barDismissed = false;
    _recomputeCounts();
    revision++;

    if (!opts.silent) {
      App.showToast(tr("PackSyncQueuedToast").arg(toDownload.length));
    }

    if (downloading) {
      const merged = _pendingBatch.slice();
      for (let e of toDownload) {
        if (!merged.some(x => x.name === e.name)) merged.push(e);
      }
      _pendingBatch = merged;
    } else {
      _startBatch(toDownload);
    }
  }

  function _startBatch(batchEntries) {
    if (!batchEntries || batchEntries.length === 0) {
      downloading = false;
      currentIndex = -1;
      activePackName = "";
      activePackTitle = "";
      activeProgressText = "";
      revision++;
      return;
    }

    downloading = true;
    _activeBatchNames = batchEntries.map(e => e.name);
    activeProgressText = "";

    const supportsSelective = (typeof Pacman !== "undefined" && Pacman && Pacman.supportsSelectiveSync === true);
    if (supportsSelective) {
      _usingLegacyQueue = false;
      // 找到首个任务索引作为默认当前项
      const firstName = batchEntries[0].name;
      for (let i = tasks.length - 1; i >= 0; i--) {
        if (tasks[i].name === firstName && tasks[i].status !== "done") {
          currentIndex = i;
          activePackName = tasks[i].name;
          activePackTitle = tasks[i].title;
          break;
        }
      }
      const payload = batchEntries.map(e => ({
        name: e.name,
        url: e.url || "",
        hash: e.hash || "",
      }));
      Pacman.loadSummary(JSON.stringify(payload), true, false);
    } else {
      // 旧客户端降级路径：绝不对子集调用 2 参 loadSummary（否则会禁用其它已装包）
      _usingLegacyQueue = true;
      _legacyQueue = batchEntries.slice();
      _legacyIndex = 0;
      _runNextLegacyDownload();
    }
    revision++;
  }

  function _runNextLegacyDownload() {
    if (_legacyIndex >= _legacyQueue.length) {
      _finishCurrentBatch();
      return;
    }
    const entry = _legacyQueue[_legacyIndex];
    let idx = -1;
    for (let i = tasks.length - 1; i >= 0; i--) {
      if (tasks[i].name === entry.name && tasks[i].status !== "done") {
        idx = i;
        break;
      }
    }
    currentIndex = idx;
    activePackName = entry.name;
    activePackTitle = localizedLabel(entry);
    activeProgressText = "";

    if (idx >= 0) {
      const next = tasks.slice();
      next[idx] = Object.assign({}, next[idx], { status: "downloading", errorMsg: "" });
      tasks = next;
      revision++;
    }

    const map = installedMap();
    const local = map[entry.name];
    if (local) {
      Pacman.enablePack(entry.name);
      if (entry.hash && local.hash !== entry.hash && typeof Pacman.upgradePack === "function") {
        Pacman.upgradePack(entry.name);
      }
      Qt.callLater(() => handleDownloadComplete());
    } else if (entry.url) {
      Pacman.downloadNewPack(entry.url, true);
    } else {
      handleDownloadError(tr("PackSyncErrEmptyUrl"));
      Qt.callLater(() => {
        _legacyIndex++;
        _runNextLegacyDownload();
      });
    }
  }

  function handleDownloadingPackage(name) {
    if (!downloading || blockingPageActive) return;

    const next = tasks.slice();
    // 结束上一个处于 downloading 状态且无报错的包
    if (currentIndex >= 0 && currentIndex < next.length && next[currentIndex].status === "downloading") {
      const prev = next[currentIndex];
      next[currentIndex] = Object.assign({}, prev, { status: "done", progressText: "" });
      const nextDn = Object.assign({}, downloadedNames);
      nextDn[prev.name] = true;
      downloadedNames = nextDn;
      pendingReconnect = true;
      if (prev.name === "freekill-core" && prev.oldHash !== prev.hash) {
        coreChanged = true;
      }
    }

    let found = -1;
    for (let i = next.length - 1; i >= 0; i--) {
      if (next[i].name === name && next[i].status !== "done") {
        found = i;
        break;
      }
    }
    if (found >= 0) {
      currentIndex = found;
      next[found] = Object.assign({}, next[found], { status: "downloading", errorMsg: "", progressText: "" });
      activePackName = next[found].name;
      activePackTitle = next[found].title;
      activeProgressText = "";
    }
    tasks = next;
    _recomputeCounts();
    revision++;
  }

  function handleTransferProgress(rawData) {
    if (!downloading || blockingPageActive) return;
    const data = normalizeData(rawData) || {};
    let msg = "";
    if (data.total_objects > 0 && data.received_objects === data.total_objects) {
      msg = tr("PackSyncResolvingDeltas")
        .arg(data.indexed_deltas || 0)
        .arg(data.total_deltas || 0);
    } else if (data.total_objects > 0) {
      const kib = Math.round((data.received_bytes || 0) / 1024);
      msg = tr("PackSyncReceivingProgress")
        .arg(data.received_objects || 0)
        .arg(data.total_objects || 0)
        .arg(kib);
    }
    activeProgressText = msg;
  }

  function handleDownloadError(rawMsg) {
    if (!downloading || blockingPageActive) return;
    const msg = String(rawMsg || tr("PackSyncErrFailed"));
    const info = _classifyError(msg);
    if (currentIndex >= 0 && currentIndex < tasks.length) {
      const next = tasks.slice();
      const t = next[currentIndex];
      next[currentIndex] = Object.assign({}, t, {
        status: "error",
        errorMsg: msg,
        repairMsg: info.msg,
        canRemoveRepair: info.canRemove && t.name !== "freekill-core",
      });
      tasks = next;
      _recomputeCounts();
      revision++;
    }
  }

  function _finishCurrentBatch() {
    Mediator.notify(null, "RefreshPackageList", "");
    _usingLegacyQueue = false;
    _legacyQueue = [];
    _legacyIndex = 0;
    _activeBatchNames = [];
    activeProgressText = "";

    if (_pendingBatch.length > 0) {
      const nextBatch = _pendingBatch.slice();
      _pendingBatch = [];
      _startBatch(nextBatch);
      return;
    }

    downloading = false;
    currentIndex = -1;
    activePackName = "";
    activePackTitle = "";
    _recomputeCounts();
    revision++;
  }

  function handleDownloadComplete() {
    if (!downloading || blockingPageActive) return;
    const map = installedMap();

    if (_usingLegacyQueue) {
      if (currentIndex >= 0 && currentIndex < tasks.length) {
        const next = tasks.slice();
        const t = next[currentIndex];
        const local = map[t.name];
        if (local && isEntryEnabled(local)) {
          next[currentIndex] = Object.assign({}, t, { status: "done", progressText: "" });
          const nextDn = Object.assign({}, downloadedNames);
          nextDn[t.name] = true;
          downloadedNames = nextDn;
          pendingReconnect = true;
          if (t.name === "freekill-core" && t.oldHash !== local.hash) coreChanged = true;
        } else if (t.status !== "error") {
          next[currentIndex] = Object.assign({}, t, {
            status: "error",
            errorMsg: tr("PackSyncErrFailed"),
          });
        }
        tasks = next;
        _recomputeCounts();
        revision++;
      }
      Mediator.notify(null, "RefreshPackageList", "");
      _legacyIndex++;
      _runNextLegacyDownload();
      return;
    }

    // loadSummary 批次完成：按磁盘实际结果收尾本批每个任务
    const next = tasks.slice();
    const nextDn = Object.assign({}, downloadedNames);
    for (let i = 0; i < next.length; i++) {
      const t = next[i];
      if (!_activeBatchNames.includes(t.name)) continue;
      if (t.status === "error") continue;
      const local = map[t.name];
      const okOnDisk = !!local && isEntryEnabled(local) && (!t.hash || local.hash === t.hash);
      if (okOnDisk || t.status === "downloading") {
        if (okOnDisk) {
          next[i] = Object.assign({}, t, { status: "done", progressText: "" });
          nextDn[t.name] = true;
          pendingReconnect = true;
          if (t.name === "freekill-core" && t.oldHash !== (local ? local.hash : t.hash)) {
            coreChanged = true;
          }
        } else {
          next[i] = Object.assign({}, t, {
            status: "error",
            errorMsg: t.errorMsg || tr("PackSyncErrVerify"),
          });
        }
      }
    }
    downloadedNames = nextDn;
    tasks = next;
    _finishCurrentBatch();
  }

  function retryFailed() {
    if (downloading) return;
    const failed = [];
    for (let i = 0; i < tasks.length; i++) {
      if (tasks[i].status === "error") {
        failed.push(enrichPack(tasks[i]));
      }
    }
    if (failed.length === 0) return;
    enqueueDownload(failed, { force: true });
  }

  function repairTask(packName) {
    if (downloading || !packName || packName === "freekill-core") return;
    Pacman.removePack(packName);
    Mediator.notify(null, "RefreshPackageList", "");
    const entry = catalogByName(packName) || tasks.find(t => t.name === packName);
    if (entry) {
      enqueueDownload([entry], { force: true });
    }
  }

  function dismissBar() {
    barDismissed = true;
    if (!downloading && !pendingReconnect) {
      tasks = [];
      completedCount = 0;
      errorCount = 0;
    }
  }

  // 一键生效：核心包退出重启，普通扩展重建客户端并返回当前服务器大厅
  function applyDownloadedPacks() {
    if (downloading) return;
    if (inStartedGame) {
      App.showToast(tr("PackSyncWaitGameOver"));
      return;
    }

    Config.saveConf();
    if (coreChanged) {
      Qt.quit();
      return;
    }

    tasks = [];
    completedCount = 0;
    errorCount = 0;
    barDismissed = false;
    App.setBusy(true);
    Backend.quitLobby(false);
    resetSession();
    justReconnected = true;
    Backend.joinServer(Config.serverAddr, Config.serverPort);
    ClientInstance.setLoginInfo(Config.screenName, Config.password);
  }
}
