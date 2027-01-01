--- 这位只能作为mixin注入到Fk中，也不会有别的子类了
---
--- 它作为整个游戏比较核心的一部分，而并非仅仅是三国杀的engine
---@class Base.ModManager : Object
---@field public extensions table<string, string[]> @ 所有mod列表及其包含的拓展包
---@field public extension_names string[] @ Mod名字的数组，为了方便排序
---@field public translations table<string, table<string, string>> @ 翻译表
---@field public boardgames { [string] : BoardGame } @ name -> game
---@field public taskdefs { [string] : TaskDef } @ name -> taskdef
local ModManager = {}

local BoardGame = require "core.boardgame"

function ModManager:initModManager()
  self.extensions = {
    ["standard"] = { "standard" },
    ["standard_cards"] = { "standard_cards" },
    ["maneuvering"] = { "maneuvering" },
    ["test"] = { "test_p_0" },
  }
  self.extension_names = { "standard", "standard_cards", "maneuvering", "test" }
  self.pkg2ext = {
    ["standard"] = "standard",
    ["standard_cards"] = "standard_cards",
    ["maneuvering"] = "maneuvering",
    ["test_p_0"] = "test",
  }
  self.extension_deps = {}
  self.loaded_extension_dirs = {}
  self.extension_boardgames = {}
  self.extension_global_skills = {}
  self.mode2ext = {}

  self.translations = {}  -- srcText --> translated

  self.boardgames = {}

  self.taskdefs = {}

  self.Base = {
    Player = require "core.player",
    RoomBase = require "core.roombase",
    ClientBase = require "client.clientbase",
    ClientPlayerBase = require "client.clientplayer_base",
    ServerRoomBase = require "server.roombase",
    ServerPlayerBase = require "server.serverplayer_base",
    GameLogic = require "server.gamelogic",
    Engine = require "core.engine",
    AI = require "server.ai",
  }
end

--- 加载所有拓展包。
---
--- Engine会在packages/下搜索所有含有init.lua的文件夹，并把它们作为拓展包加载进来。
---
--- 这样的init.lua可以返回单个拓展包，也可以返回拓展包数组，或者什么都不返回。
---
--- 标包和标准卡牌包比较特殊，它们永远会在第一个加载。
---@param self Engine FIXME
---@return nil
function ModManager:loadPackages()
  if FileIO.pwd():endsWith("packages/freekill-core") then
    UsingNewCore = true
    FileIO.cd("../..")
  end
  local directories = FileIO.ls("packages")
  -- 固定包加载顺序，避免目录遍历顺序和 locale 差异导致两端卡牌 id 错位。
  local function byte_lt(a, b)
    local n = math.min(#a, #b)
    for i = 1, n do
      local ca, cb = a:byte(i), b:byte(i)
      if ca ~= cb then
        return ca < cb
      end
    end
    return #a < #b
  end
  table.sort(directories, byte_lt)

  -- load standard & standard_cards first
  if UsingNewCore then
    require("packages.freekill-core.standard"):install(self)
    require("packages.freekill-core.standard_cards"):install(self)
    require("packages.freekill-core.maneuvering"):install(self)
    require("packages.freekill-core.test"):install(self)
    table.removeOne(directories, "freekill-core")
  else
    require("packages.standard"):install(self)
    require("packages.standard_cards"):install(self)
    require("packages.maneuvering"):install(self)
    require("packages.test"):install(self)
  end
  table.removeOne(directories, "standard")
  table.removeOne(directories, "standard_cards")
  table.removeOne(directories, "maneuvering")
  table.removeOne(directories, "test")

  ---@type string[]
  local _disable_packs = json.decode(fk.GetDisabledPacks())

  fk.qInfo("[ModManager] Loading extensions...")

  local builtinExts = {
    ["standard"] = true,
    ["standard_cards"] = true,
    ["maneuvering"] = true,
    ["test"] = true,
    ["freekill-core"] = true,
  }

  -- 记录内置扩展自带的模式
  if self.game_modes then
    for modeName in pairs(self.game_modes) do
      self.mode2ext[modeName] = "freekill-core"
    end
  end

  local function countTableKeys(t)
    if not t then return 0 end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
  end

  local function countGlobalStatusSkills(t)
    if not t then return 0 end
    local n = 0
    for _, list in pairs(t) do
      if type(list) == "table" then n = n + #list end
    end
    return n
  end

  local origRequire = require
  local origPcall, origXpcall = pcall, xpcall
  local unpackRet = table.unpack or unpack

  for _, dir in ipairs(directories) do
    if (not string.find(dir, ".disabled")) and not table.contains(_disable_packs, dir)
      and FileIO.isDir("packages/" .. dir)
      and FileIO.exists("packages/" .. dir .. "/init.lua") then

      local prevBoardgames = {}
      for bgName in pairs(self.boardgames) do prevBoardgames[bgName] = true end
      local prevModes = {}
      if self.game_modes then
        for modeName in pairs(self.game_modes) do prevModes[modeName] = true end
      end
      local prevGlobalTrigger = self.global_trigger and #self.global_trigger or 0
      local prevGlobalStatus = countGlobalStatusSkills(self.global_status_skill)
      local prevPoxi = countTableKeys(self.poxi_methods)
      local prevMini = countTableKeys(self.mini_games)

      local deps = {}
      local softRequireDepth = 0
      local function depsRequire(modname)
        -- 先执行 origRequire，只有实际加载成功时才记录依赖；
        -- 避免 pcall(function() require("packages.xxx") end) 这类可选加载把服务器上不存在的包误记为硬依赖。
        local ret = table.pack(origRequire(modname))
        if type(modname) == "string" and softRequireDepth == 0 then
          local dep = modname:match("^packages%.([^%.]+)") or modname:match("^packages/([^/]+)")
          if dep and dep ~= dir and not builtinExts[dep] then
            table.insertIfNeed(deps, dep)
          end
        end
        return table.unpack(ret, 1, ret.n)
      end
      require = depsRequire
      pcall = function(f, ...)
        if f == depsRequire then
          softRequireDepth = softRequireDepth + 1
          local ret = table.pack(origPcall(f, ...))
          softRequireDepth = softRequireDepth - 1
          return table.unpack(ret, 1, ret.n)
        end
        return origPcall(f, ...)
      end
      xpcall = function(f, handler, ...)
        if f == depsRequire then
          softRequireDepth = softRequireDepth + 1
          local ret = table.pack(origXpcall(f, handler, ...))
          softRequireDepth = softRequireDepth - 1
          return table.unpack(ret, 1, ret.n)
        end
        return origXpcall(f, handler, ...)
      end

      local pack = Pcall(origRequire, string.format("packages.%s", dir))
      require = origRequire
      pcall = origPcall
      xpcall = origXpcall
      self.loaded_extension_dirs[dir] = true

      -- Note that instance of Package is a table too
      -- so dont use type(pack) == "table" here
      if type(pack) == "table" then
        table.insert(self.extension_names, dir)
        if pack[1] ~= nil then
          self.extensions[dir] = {}
          for _, p in ipairs(pack) do
            table.insert(self.extensions[dir], p.name)
            self.pkg2ext[p.name] = dir
            p:install(self)
          end
        else
          self.extensions[dir] = { pack.name }
          self.pkg2ext[pack.name] = dir
          pack:install(self)
        end
      end

      self.extension_deps[dir] = deps

      local addedBgs = {}
      for bgName in pairs(self.boardgames) do
        if not prevBoardgames[bgName] then
          table.insert(addedBgs, bgName)
        end
      end
      if #addedBgs > 0 then
        self.extension_boardgames[dir] = addedBgs
      end

      if self.game_modes then
        for modeName in pairs(self.game_modes) do
          if not prevModes[modeName] then
            self.mode2ext[modeName] = dir
          end
        end
      end

      local hasGlobal =
        (self.global_trigger and #self.global_trigger or 0) > prevGlobalTrigger or
        countGlobalStatusSkills(self.global_status_skill) > prevGlobalStatus or
        countTableKeys(self.poxi_methods) > prevPoxi or
        countTableKeys(self.mini_games) > prevMini
      if hasGlobal then
        self.extension_global_skills[dir] = true
      end
    end
  end

  local completeLog
  if #self.extension_names > 0 then
    completeLog = string.format("[ModManager] Loaded %d extension(s):", #self.extension_names) ..
      "\n - " .. table.concat(self.extension_names, ", ")
  else
    completeLog = "No extension loaded."
  end
  fk.qInfo(completeLog)

  if UsingNewCore then
    FileIO.cd("packages/freekill-core")
  end
end

--- 向翻译表中加载新的翻译表。
---@param t table<string, string> @ 要加载的翻译表，这是一个 原文 --> 译文 的键值对表
---@param lang? string @ 目标语言，默认为zh_CN
function ModManager:loadTranslationTable(t, lang)
  assert(type(t) == "table")
  lang = lang or "zh_CN"
  self.translations[lang] = self.translations[lang] or {}
  for k, v in pairs(t) do
    if type(k) == "string" and type(v) == "string" then
      self.translations[lang][k] = v
    end
  end
end

--- 翻译一段文本。其实就是从翻译表中去找
---@param src string @ 要翻译的文本
---@param lang? string @ 要使用的语言，默认读取config
function ModManager:translate(src, lang)
  lang = lang or (Config.language or "zh_CN")
  if not self.translations[lang] then lang = "zh_CN" end
  local ret = self.translations[lang][src]
  return ret or src
end

---@param game BoardGameSpec
function ModManager:addBoardGame(game)
  self.boardgames[game.name] = BoardGame:new(game)
end

---@param name string 游戏模式名 并非桌游类型
---@return BoardGame
function ModManager:getBoardGame(name)
  local gameMode = Fk.game_modes[name or ""]
  local gameName = gameMode and gameMode.game_name
  local ret = self.boardgames[gameName or "lunarltk"]
  if ret then return ret end
  return BoardGame {
    name = "lunarltk",
    room_klass = Room,
    client_klass = Client,
    engine = Fk,
    page = {
      uri = "LunarLtk.Pages",
      name = "Room",
    }
  }
end

--- 返回小包所属的 mod 目录名
---@param pkg_name string
---@return string
function ModManager:getExtensionName(pkg_name)
  return (self.pkg2ext and self.pkg2ext[pkg_name]) or pkg_name
end

--- 将 disabled_packs 中出现的大包（mod 目录名）展开为其包含的所有小包名，
--- 确保服务端/客户端及第三方扩展直接按小包名判断时都能正确生效。
---@param disabled_packs? string[]
---@return string[]
function ModManager:expandDisabledPacks(disabled_packs)
  local ret = {}
  if type(disabled_packs) ~= "table" then return ret end
  for _, name in ipairs(disabled_packs) do
    table.insertIfNeed(ret, name)
    local subs = self.extensions and self.extensions[name]
    if subs then
      for _, sub in ipairs(subs) do
        table.insertIfNeed(ret, sub)
      end
    end
  end
  return ret
end

--- 汇总服务端已加载扩展包的完整元信息（目录、小包、模式、武将/卡牌统计、依赖与卡牌包加载次序），
--- 供服务端精准判断房间所需扩展包并向客户端下发可读的扩展包目录。
---@return table
function ModManager:getPackMetadata()
  local builtinExts = {
    ["standard"] = true,
    ["standard_cards"] = true,
    ["maneuvering"] = true,
    ["test"] = true,
    ["freekill-core"] = true,
  }

  local pkgTypeNames = {
    [1] = "general",
    [2] = "card",
    [3] = "special",
    [4] = "ui",
    [5] = "skin",
  }

  local function trExact(key, lang)
    local t = self.translations and self.translations[lang]
    local v = t and t[key]
    if type(v) == "string" and v ~= "" and v ~= key then
      return v
    end
    return ""
  end

  -- 严格按 Engine:postLoad() 加载顺序记录所有非内置卡牌包扩展的次序，
  -- 用于确保启用扩展卡牌包时客户端与服务端 card.id 一致。
  local cardPackExtsOrdered = {}
  local cardPackOrderMap = {}
  for _, pkname in ipairs(self.package_names or {}) do
    local pkg = self.packages and self.packages[pkname]
    if pkg and pkg.type == 2 and pkg.cards and #pkg.cards > 0 then
      local ext = self:getExtensionName(pkname)
      if not builtinExts[ext] and cardPackOrderMap[ext] == nil then
        table.insert(cardPackExtsOrdered, ext)
        cardPackOrderMap[ext] = #cardPackExtsOrdered - 1
      end
    end
  end

  -- 标记哪些扩展属于非 lunarltk 桌游（含其依赖扩展），以便过滤 modeDisabled
  local otherBgExts = {}
  local extToModes = {}
  if self.mode2ext then
    for modeName, ext in pairs(self.mode2ext) do
      if not extToModes[ext] then extToModes[ext] = {} end
      table.insert(extToModes[ext], modeName)
    end
  end

  local extensions = {}
  for _, dir in ipairs(self.extension_names or {}) do
    if not builtinExts[dir] then
      local pkgs = {}
      local modes = {}
      local seenModes = {}

      for _, pkname in ipairs(self.extensions[dir] or {}) do
        local pkg = self.packages and self.packages[pkname]
        if pkg then
          local genCnt = 0
          for _, g in ipairs(pkg.generals or {}) do
            if not g.total_hidden then genCnt = genCnt + 1 end
          end
          local cardCnt = pkg.cards and #pkg.cards or 0
          table.insert(pkgs, {
            name = pkname,
            label = trExact(pkname, "zh_CN"),
            labelEn = trExact(pkname, "en_US"),
            type = pkgTypeNames[pkg.type] or "special",
            generalCount = genCnt,
            cardCount = cardCnt,
          })

          for _, gm in ipairs(pkg.game_modes or {}) do
            if not seenModes[gm.name] then
              seenModes[gm.name] = true
              local bg = self:getBoardGame(gm.name)
              local gameName = (gm.game_name and gm.game_name ~= "") and gm.game_name or (bg and bg.name) or "lunarltk"
              table.insert(modes, {
                name = gm.name,
                label = trExact(gm.name, "zh_CN"),
                labelEn = trExact(gm.name, "en_US"),
                gameName = gameName,
                minPlayer = gm.minPlayer or 1,
                maxPlayer = gm.maxPlayer or 10,
                playerNums = gm.playerNums,
              })
            end
          end
        end
      end

      -- 补充直接通过 Fk:addGameMode 注册的模式
      for _, modeName in ipairs(extToModes[dir] or {}) do
        local gm = self.game_modes and self.game_modes[modeName]
        if gm and not seenModes[modeName] then
          seenModes[modeName] = true
          local bg = self:getBoardGame(gm.name)
          local gameName = (gm.game_name and gm.game_name ~= "") and gm.game_name or (bg and bg.name) or "lunarltk"
          table.insert(modes, {
            name = gm.name,
            label = trExact(gm.name, "zh_CN"),
            labelEn = trExact(gm.name, "en_US"),
            gameName = gameName,
            minPlayer = gm.minPlayer or 1,
            maxPlayer = gm.maxPlayer or 10,
            playerNums = gm.playerNums,
          })
        end
      end

      local label = trExact(dir, "zh_CN")
      local labelEn = trExact(dir, "en_US")
      if label == "" then
        if #modes == 1 and modes[1].label ~= "" then
          label = modes[1].label
        elseif #pkgs == 1 and pkgs[1].label ~= "" then
          label = pkgs[1].label
        end
      end
      if labelEn == "" then
        if #modes == 1 and modes[1].labelEn ~= "" then
          labelEn = modes[1].labelEn
        elseif #pkgs == 1 and pkgs[1].labelEn ~= "" then
          labelEn = pkgs[1].labelEn
        end
      end

      local bgs = self.extension_boardgames and self.extension_boardgames[dir] or {}
      for _, bgName in ipairs(bgs) do
        if bgName ~= "lunarltk" then
          otherBgExts[dir] = true
        end
      end

      local validDeps = {}
      for _, dep in ipairs(self.extension_deps and self.extension_deps[dir] or {}) do
        if type(dep) == "string" and dep ~= dir and not builtinExts[dep]
          and ((self.loaded_extension_dirs and self.loaded_extension_dirs[dep]) or self.extensions[dep]) then
          table.insert(validDeps, dep)
        end
      end

      extensions[dir] = {
        name = dir,
        label = label,
        labelEn = labelEn,
        boardGames = bgs,
        deps = validDeps,
        hasCardPack = cardPackOrderMap[dir] ~= nil,
        cardPackOrder = cardPackOrderMap[dir] or -1,
        hasGlobalSkills = self.extension_global_skills and self.extension_global_skills[dir] == true or false,
        packages = pkgs,
        modes = modes,
      }
    end
  end

  local modeToBoardGame = {}
  local modeToExt = {}
  local modeDisabled = {}
  for modeName, gm in pairs(self.game_modes or {}) do
    local bg = self:getBoardGame(modeName)
    local bgName = (gm.game_name and gm.game_name ~= "") and gm.game_name or (bg and bg.name) or "lunarltk"
    modeToBoardGame[modeName] = bgName
    modeToExt[modeName] = (self.mode2ext and self.mode2ext[modeName]) or "freekill-core"

    if bgName == "lunarltk" and self.game_mode_disabled and self.game_mode_disabled[modeName] then
      local filtered = {}
      for _, pkname in ipairs(self.game_mode_disabled[modeName]) do
        local ext = self:getExtensionName(pkname)
        if not builtinExts[ext] and not otherBgExts[ext] then
          table.insert(filtered, pkname)
        end
      end
      if #filtered > 0 then
        modeDisabled[modeName] = filtered
      end
    end
  end

  return {
    extensions = extensions,
    modeToBoardGame = modeToBoardGame,
    modeToExt = modeToExt,
    modeDisabled = modeDisabled,
    cardPackExtsOrdered = cardPackExtsOrdered,
  }
end

local TaskDef = require "core.task_def"

---@param t TaskDefSpec
function ModManager:addTaskDef(t)
  -- 原样传递 allow_client 权限（仅显式 false 才禁止客户端触发，未声明默认放行以兼容既有扩展）
  local def = TaskDef:new(t.type, t.allow_client)
  def.handler = t.handler
  if self.taskdefs[def.type] then
    fk.qCritical(string.format("Duplicated task type %s detected. Skipping.", def.type))
    return
  end

  self.taskdefs[def.type] = def
end

---@return TaskDef?
function ModManager:getTaskDef(tp)
  return self.taskdefs[tp]
end

--- 获知当前的Engine是跑在服务端还是客户端，并返回相应的实例。
---@return AbstractRoom
function ModManager:currentRoom()
  if RoomInstance then
    return RoomInstance
  end
  return ClientInstance
end

return ModManager
