import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

import Fk
import Fk.Components.Common
import Fk.Widgets as W

Item {
  id: root

  property string gameMode: ""

  property string activeCategory: "all"
  property bool onlyFavorites: false
  property int selectedPlayerCount: 0
  property string searchText: ""

  property var allModes: []
  property var visibleSections: []
  property var favoriteMap: ({})
  property int lunarltkCount: 0
  property int boardgameCount: 0
  property int favoriteCount: 0
  property int missingPackCount: 0
  property int missingModeCount: 0
  property int missingContentExtCount: 0
  property var loadedModes: []
  readonly property bool hasBothCategories: lunarltkCount > 0 && boardgameCount > 0
  readonly property bool hasActiveFilters: onlyFavorites || selectedPlayerCount > 0 || searchText.trim() !== ""

  property bool playerFilterOpen: false
  property real playerDropdownX: 0
  property real playerDropdownY: 46
  property bool rulesPreviewOpen: false
  property string previewMarkdown: ""

  readonly property int gridSpacing: 10
  readonly property real gridAreaWidth: Math.max(240, modeFlickable.width - 14)
  readonly property int gridColumns: Math.max(2, Math.min(4, Math.floor((gridAreaWidth + gridSpacing) / 224)))
  readonly property real cardWidth: Math.floor((gridAreaWidth - (gridColumns - 1) * gridSpacing) / gridColumns)
  readonly property int cardHeight: 92

  readonly property var selectedModeObj: {
    for (let i = 0; i < allModes.length; i++) {
      if (allModes[i].id === gameMode) return allModes[i];
    }
    return null;
  }

  onVisibleChanged: {
    if (!visible) {
      playerFilterOpen = false;
      rulesPreviewOpen = false;
      searchInput.focus = false;
    }
  }

  function stripHtmlTags(text) {
    if (!text) return "";
    return String(text)
      .replace(/<\/?[a-zA-Z][^>]*>/g, "")
      .replace(/\s+/g, " ")
      .trim();
  }

  function stripSummaryMarkup(text) {
    if (!text) return "";
    return String(text)
      .replace(/<\/?[a-zA-Z][^>]*>/g, "")
      .replace(/!\[[^\]]*\]\([^)]*\)/g, "")
      .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
      .replace(/^\s*[-*•>]+\s+/, "")
      .replace(/\*\*|~~|`/g, "")
      .replace(/\s+/g, " ")
      .trim();
  }

  function resolveModeCover(extName, modeId, bgName) {
    if (!extName) return "";
    const suffixes = [".jpg", ".png", ".jpeg"];
    const candidates = [
      ["/image/mode/", modeId],
    ];
    if (bgName && bgName !== modeId) {
      candidates.push(["/image/mode/", bgName]);
    }
    candidates.push(["/image/", "cover"]);
    for (let i = 0; i < candidates.length; i++) {
      const dir = candidates[i][0];
      const base = candidates[i][1];
      for (let j = 0; j < suffixes.length; j++) {
        const found = SkinBank.searchPkgResourceWithExtension(extName, dir, base, suffixes[j]);
        if (found) return found;
      }
    }
    return "";
  }

  function formatPlayerCount(minP, maxP, playerNums) {
    if (Array.isArray(playerNums) && playerNums.length > 0) {
      const nums = playerNums.slice().sort((a, b) => a - b);
      if (nums.length === 1) {
        return Lua.tr("ModePlayersExact").arg(nums[0]);
      }
      let contiguous = true;
      for (let i = 1; i < nums.length; i++) {
        if (nums[i] !== nums[i - 1] + 1) {
          contiguous = false;
          break;
        }
      }
      if (contiguous) {
        return Lua.tr("ModePlayersRange").arg(nums[0]).arg(nums[nums.length - 1]);
      }
      return Lua.tr("ModePlayersExact").arg(nums.join("/"));
    }
    if (minP === maxP) {
      return Lua.tr("ModePlayersExact").arg(minP);
    }
    return Lua.tr("ModePlayersRange").arg(minP).arg(maxP);
  }

  function supportsPlayerCount(mode, count) {
    if (count <= 0) return true;
    const nums = mode.playerNums;
    if (Array.isArray(nums) && nums.length > 0) {
      if (count >= 7) {
        return nums.some(n => n >= 7);
      }
      return nums.indexOf(count) !== -1;
    }
    if (count >= 7) {
      return mode.maxPlayer >= 7;
    }
    return count >= mode.minPlayer && count <= mode.maxPlayer;
  }

  function syncFavorites() {
    const map = {};
    const list = Config.favoriteModes ?? [];
    for (let i = 0; i < list.length; i++) {
      map[list[i]] = true;
    }
    favoriteMap = map;

    let availableFavs = 0;
    for (let i = 0; i < allModes.length; i++) {
      if (map[allModes[i].id]) availableFavs++;
    }
    favoriteCount = availableFavs;
  }

  function toggleFavorite(modeId) {
    const list = Config.favoriteModes ?? [];
    const next = [];
    let removed = false;
    for (let i = 0; i < list.length; i++) {
      const item = list[i];
      if (item === modeId) {
        removed = true;
      } else if (next.indexOf(item) === -1) {
        next.push(item);
      }
    }
    if (!removed) {
      next.push(modeId);
    }
    Config.favoriteModes = next;
    Config.saveConf();
    syncFavorites();
    rebuildSections();
  }

  function selectMode(modeId) {
    if (root.gameMode !== modeId) {
      root.gameMode = modeId;
    }
    Config.preferedMode = modeId;
  }

  function rebuildAllModes() {
    // 按需同步模式下，隐藏本机残留但当前服务器未安装的模式（如跨服切服后其它服的扩展）
    const modes = Config.serverPackSyncSupported
      ? root.loadedModes.filter(m => PackSync.isModeAllowedOnServer(m.id))
      : root.loadedModes.slice();
    const loadedSet = {};
    let ltkCnt = 0;
    let bgCnt = 0;

    for (let i = 0; i < modes.length; i++) {
      loadedSet[modes[i].id] = true;
      if (modes[i].isBoardGame) bgCnt++;
      else ltkCnt++;
    }

    let missModes = [];
    if (Config.serverPackSyncSupported) {
      missModes = PackSync.missingModes(loadedSet);
      for (let i = 0; i < missModes.length; i++) {
        const m = missModes[i];
        const titlePlain = stripHtmlTags(m.title) || m.id;
        const pkgPlain = stripHtmlTags(m.extTitle) || m.extName;
        const showPkgTag = pkgPlain !== "" && pkgPlain.toLowerCase() !== titlePlain.toLowerCase();
        if (m.isBoardGame) bgCnt++;
        else ltkCnt++;

        modes.push({
          id: m.id,
          title: titlePlain,
          pkgName: m.extName,
          pkgTitle: pkgPlain,
          showPkgTag: showPkgTag,
          boardgame: m.gameName,
          isBoardGame: m.isBoardGame,
          coverUrl: "",
          minPlayer: m.minPlayer,
          maxPlayer: m.maxPlayer,
          playerNums: m.playerNums,
          playersLabel: formatPlayerCount(m.minPlayer, m.maxPlayer, m.playerNums),
          supportsAi: true,
          hasDesc: false,
          summary: PackSync.formatContentSummary(m.entry, false),
          notInstalled: true,
          searchBlob: [
            titlePlain,
            m.id,
            pkgPlain,
            m.extName,
            m.gameName,
          ].join(" ").toLowerCase(),
        });
      }

      const unavailable = PackSync.unavailableServerPacks();
      root.missingPackCount = unavailable.length;
      root.missingModeCount = missModes.length;
      const genSet = {};
      for (let g of PackSync.missingGeneralExtensions()) genSet[g.name] = true;
      for (let c of PackSync.missingCardExtensions()) genSet[c.name] = true;
      root.missingContentExtCount = Object.keys(genSet).length;
    } else {
      root.missingPackCount = 0;
      root.missingModeCount = 0;
      root.missingContentExtCount = 0;
    }

    root.allModes = modes;
    root.lunarltkCount = ltkCnt;
    root.boardgameCount = bgCnt;
    // 若当前已选中的模式不在本服务器可用列表中（如切服后残留），回退到本服有效模式。
    // 注意：Component.onCompleted 首次调用 rebuildAllModes 时 root.gameMode 尚未初始化（仍为空串），
    // 不能在这里覆写 Config.preferedMode，否则每次打开创建房间都会把上次记住的模式重置回身份模式。
    if (root.gameMode !== "" && modes.length > 0 && !modes.some(m => m.id === root.gameMode)) {
      const preferred = modes.find(m => m.id === Config.preferedMode && !m.notInstalled)
        || modes.find(m => m.id === "aaa_role_mode" && !m.notInstalled)
        || modes.find(m => !m.notInstalled)
        || modes[0];
      if (preferred) {
        root.gameMode = preferred.id;
        Config.preferedMode = preferred.id;
      }
    }
    syncFavorites();
    rebuildSections();
  }

  Connections {
    target: PackSync
    function onRevisionChanged() {
      if (root.loadedModes.length > 0 || Config.serverPackSyncSupported) {
        root.rebuildAllModes();
      }
    }
  }

  function openRulesPreview() {
    const m = root.selectedModeObj;
    if (!m || !m.hasDesc) return;
    previewMarkdown = Lua.tr(":" + m.id);
    playerFilterOpen = false;
    rulesPreviewOpen = true;
    rulesFlickable.contentY = 0;
    rulesOverlay.forceActiveFocus();
  }

  function resetFilters() {
    onlyFavorites = false;
    selectedPlayerCount = 0;
    searchText = "";
    searchInput.text = "";
    rebuildSections();
  }

  function rebuildSections() {
    const q = searchText.trim().toLowerCase();
    const ltkModes = [];
    const bgModes = [];

    for (let i = 0; i < allModes.length; i++) {
      const m = allModes[i];
      if (activeCategory === "lunarltk" && m.isBoardGame) continue;
      if (activeCategory === "boardgame" && !m.isBoardGame) continue;
      if (onlyFavorites && !favoriteMap[m.id]) continue;
      if (!supportsPlayerCount(m, selectedPlayerCount)) continue;
      if (q !== "" && m.searchBlob.indexOf(q) === -1) continue;

      if (m.isBoardGame) {
        bgModes.push(m);
      } else {
        ltkModes.push(m);
      }
    }

    const sections = [];
    const showHeaders = activeCategory === "all" && hasBothCategories;

    if (ltkModes.length > 0) {
      sections.push({
        key: "lunarltk",
        title: showHeaders ? Lua.tr("LunarLTK Modes") : "",
        count: ltkModes.length,
        modes: ltkModes,
      });
    }
    if (bgModes.length > 0) {
      sections.push({
        key: "boardgame",
        title: showHeaders ? Lua.tr("Board Games") : "",
        count: bgModes.length,
        modes: bgModes,
      });
    }

    visibleSections = sections;
  }

  MouseArea {
    anchors.fill: parent
    z: -1
    onClicked: {
      searchInput.focus = false;
      playerFilterOpen = false;
    }
  }

  ColumnLayout {
    id: mainLayout
    anchors.fill: parent
    anchors.topMargin: 12
    anchors.rightMargin: 16
    anchors.bottomMargin: 4
    spacing: 10

    RowLayout {
      id: topBar
      Layout.fillWidth: true
      Layout.preferredHeight: 34
      spacing: 8

      Rectangle {
        id: categoryBar
        visible: root.hasBothCategories
        Layout.preferredHeight: 34
        Layout.preferredWidth: segRow.implicitWidth + 6
        radius: 8
        color: "#EAEAEF"

        Row {
          id: segRow
          anchors.centerIn: parent
          spacing: 2

          Repeater {
            model: [
              { key: "all", label: Lua.tr("All"), count: root.allModes.length },
              { key: "lunarltk", label: Lua.tr("lunarltk"), count: root.lunarltkCount },
              { key: "boardgame", label: Lua.tr("Board Games"), count: root.boardgameCount },
            ]

            delegate: Rectangle {
              id: segPill
              required property var modelData
              readonly property bool active: root.activeCategory === modelData.key

              height: 28
              width: segInner.implicitWidth + 18
              radius: 6
              color: active ? "#FFFFFF" : (segHover.hovered ? "#DFDFE6" : "transparent")
              border.color: active ? "#DCDCE2" : "transparent"
              border.width: active ? 1 : 0

              Behavior on color {
                ColorAnimation { duration: 140; easing.type: Easing.OutQuad }
              }

              Row {
                id: segInner
                anchors.centerIn: parent
                spacing: 5

                Text {
                  text: segPill.modelData.label
                  font.pixelSize: 13
                  font.bold: segPill.active
                  color: segPill.active ? "#1D1D1F" : "#5A5A62"
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  text: segPill.modelData.count
                  font.pixelSize: 11
                  font.bold: segPill.active
                  color: segPill.active ? "#E81A62" : "#8E8E93"
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              HoverHandler { id: segHover }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  searchInput.focus = false;
                  playerFilterOpen = false;
                  if (root.activeCategory !== segPill.modelData.key) {
                    root.activeCategory = segPill.modelData.key;
                    root.rebuildSections();
                    modeFlickable.contentY = 0;
                  }
                }
              }
            }
          }
        }
      }

      Rectangle {
        id: favFilterPill
        Layout.preferredHeight: 34
        Layout.preferredWidth: favInner.implicitWidth + 18
        radius: 8
        color: root.onlyFavorites
          ? "#FFF7E0"
          : (favHover.hovered ? "#E2E2E8" : "#EAEAEF")
        border.color: root.onlyFavorites ? "#E8B949" : "transparent"
        border.width: root.onlyFavorites ? 1 : 0

        Behavior on color {
          ColorAnimation { duration: 140; easing.type: Easing.OutQuad }
        }

        Row {
          id: favInner
          anchors.centerIn: parent
          spacing: 5

          Image {
            width: 14
            height: 14
            anchors.verticalCenter: parent.verticalCenter
            sourceSize: Qt.size(28, 28)
            source: Cpp.path + (root.onlyFavorites
              ? "/image/symbolic/status/starred-symbolic.svg"
              : "/image/symbolic/status/non-starred-symbolic.svg")
            opacity: root.onlyFavorites ? 1.0 : 0.65
            layer.enabled: root.onlyFavorites
            layer.effect: ColorOverlay { color: "#D98A00" }
          }

          Text {
            text: Lua.tr("Favorites")
            font.pixelSize: 13
            font.bold: root.onlyFavorites
            color: root.onlyFavorites ? "#8A5600" : "#52525B"
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            visible: root.favoriteCount > 0
            text: root.favoriteCount
            font.pixelSize: 11
            font.bold: root.onlyFavorites
            color: root.onlyFavorites ? "#B87400" : "#8E8E93"
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        HoverHandler { id: favHover }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            searchInput.focus = false;
            playerFilterOpen = false;
            root.onlyFavorites = !root.onlyFavorites;
            root.rebuildSections();
            modeFlickable.contentY = 0;
          }
        }
      }

      Rectangle {
        id: playerFilterBtn
        readonly property bool filtered: root.selectedPlayerCount > 0
        Layout.preferredHeight: 34
        Layout.preferredWidth: playerBtnInner.implicitWidth + 18
        radius: 8
        color: filtered
          ? "#FFF5F8"
          : (playerBtnHover.hovered || root.playerFilterOpen ? "#E2E2E8" : "#EAEAEF")
        border.color: filtered ? "#E81A62" : (root.playerFilterOpen ? "#C8C8D0" : "transparent")
        border.width: (filtered || root.playerFilterOpen) ? 1 : 0

        Behavior on color {
          ColorAnimation { duration: 140; easing.type: Easing.OutQuad }
        }

        Row {
          id: playerBtnInner
          anchors.centerIn: parent
          spacing: 4

          Text {
            text: {
              if (root.selectedPlayerCount <= 0) return Lua.tr("Players");
              if (root.selectedPlayerCount >= 7) return Lua.tr("ModePlayersPlus").arg(7);
              return Lua.tr("ModePlayersExact").arg(root.selectedPlayerCount);
            }
            font.pixelSize: 13
            font.bold: playerFilterBtn.filtered
            color: playerFilterBtn.filtered ? "#B8114C" : "#52525B"
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            text: root.playerFilterOpen ? "▴" : "▾"
            font.pixelSize: 10
            color: playerFilterBtn.filtered ? "#B8114C" : "#71717A"
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        HoverHandler { id: playerBtnHover }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            searchInput.focus = false;
            if (!root.playerFilterOpen) {
              const pt = playerFilterBtn.mapToItem(root, 0, playerFilterBtn.height + 4);
              root.playerDropdownX = Math.max(0, Math.min(pt.x, root.width - 136));
              root.playerDropdownY = pt.y;
            }
            root.playerFilterOpen = !root.playerFilterOpen;
          }
        }
      }

      Item {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
      }

      Rectangle {
        id: searchBox
        Layout.fillWidth: true
        Layout.minimumWidth: 118
        Layout.maximumWidth: 224
        Layout.preferredWidth: 204
        Layout.preferredHeight: 34
        radius: 8
        color: "#FFFFFF"
        border.color: searchInput.activeFocus ? "#E81A62" : (searchHover.hovered ? "#C4C4CC" : "#DCDCE2")
        border.width: searchInput.activeFocus ? 2 : 1

        Behavior on border.color {
          ColorAnimation { duration: 140 }
        }

        HoverHandler { id: searchHover }

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: 9
          anchors.rightMargin: 6
          spacing: 6

          Image {
            Layout.preferredWidth: 14
            Layout.preferredHeight: 14
            sourceSize: Qt.size(28, 28)
            source: Cpp.path + "/image/symbolic/actions/system-search-symbolic.svg"
            opacity: searchInput.activeFocus ? 0.75 : 0.45
          }

          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Text {
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              text: Lua.tr("Search mode or board game...")
              color: "#9A9AA2"
              font.pixelSize: 13
              elide: Text.ElideRight
              visible: searchInput.text === ""
            }

            TextInput {
              id: searchInput
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              font.pixelSize: 13
              color: "#1D1D1F"
              selectionColor: "#FCE4EC"
              selectedTextColor: "#1D1D1F"
              selectByMouse: true
              onTextChanged: {
                root.searchText = text;
                root.rebuildSections();
                modeFlickable.contentY = 0;
              }
              Keys.onEscapePressed: (event) => {
                if (text !== "") {
                  text = "";
                } else {
                  focus = false;
                }
                event.accepted = true;
              }
            }
          }

          Rectangle {
            visible: searchInput.text !== ""
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 10
            color: clearHover.hovered ? "#EAEAEF" : "transparent"

            Image {
              anchors.centerIn: parent
              width: 12
              height: 12
              sourceSize: Qt.size(24, 24)
              source: Cpp.path + "/image/symbolic/actions/edit-clear-symbolic.svg"
              opacity: clearHover.hovered ? 0.8 : 0.5
            }

            HoverHandler { id: clearHover }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                searchInput.text = "";
                searchInput.forceActiveFocus();
              }
            }
          }
        }
      }
    }

    Rectangle {
      id: missingPackBanner
      visible: Config.serverPackSyncSupported && root.missingPackCount > 0
      Layout.fillWidth: true
      Layout.preferredHeight: Math.max(42, modeBannerRow.implicitHeight + 12)
      radius: 8
      color: "#FFFBEB"
      border.color: "#F59E0B"
      border.width: 1

      RowLayout {
        id: modeBannerRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12
        anchors.rightMargin: 10
        spacing: 10

        Text {
          Layout.fillWidth: true
          text: PackSync.tr("PackSyncCreateBanner")
            .arg(root.missingPackCount)
            .arg(root.missingModeCount)
            .arg(root.missingContentExtCount)
          font.pixelSize: 12
          font.bold: true
          color: "#92400E"
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }

        PackActionButton {
          compact: true
          primary: true
          accentColor: "#D97706"
          text: PackSync.tr("PackSyncViewAndDownload")
          Layout.preferredWidth: implicitWidth
          Layout.minimumWidth: implicitWidth
          Layout.preferredHeight: implicitHeight
          onClicked: {
            PackSync.promptMissingPacks({
              reason: "create_room",
              gameMode: root.gameMode,
              packs: PackSync.unavailableServerPacks(),
            });
          }
        }
      }
    }

    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true

      Flickable {
        id: modeFlickable
        anchors.fill: parent
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: sectionsCol.implicitHeight + 8

        ScrollBar.vertical: W.CommonScrollBar {}

        Column {
          id: sectionsCol
          width: root.gridAreaWidth
          spacing: 16

          Repeater {
            model: root.visibleSections

            delegate: Column {
              id: sectionBlock
              required property var modelData
              width: sectionsCol.width
              spacing: 10

              RowLayout {
                visible: sectionBlock.modelData.title !== ""
                width: parent.width
                height: 22
                spacing: 8

                Text {
                  text: sectionBlock.modelData.title
                  font.pixelSize: 13
                  font.bold: true
                  color: "#52525B"
                }

                Rectangle {
                  Layout.preferredHeight: 18
                  Layout.preferredWidth: secCountTxt.implicitWidth + 12
                  radius: 9
                  color: "#EAEAEF"

                  Text {
                    id: secCountTxt
                    anchors.centerIn: parent
                    text: sectionBlock.modelData.count
                    font.pixelSize: 11
                    font.bold: true
                    color: "#71717A"
                  }
                }

                Rectangle {
                  Layout.fillWidth: true
                  Layout.preferredHeight: 1
                  color: "#E4E4E9"
                }
              }

              Grid {
                width: parent.width
                columns: root.gridColumns
                columnSpacing: root.gridSpacing
                rowSpacing: root.gridSpacing

                Repeater {
                  model: sectionBlock.modelData.modes

                  delegate: Rectangle {
                    id: modeCard
                    required property var modelData
                    readonly property bool notInstalled: !!modelData.notInstalled
                    readonly property bool isSelected: !notInstalled && root.gameMode === modelData.id
                    readonly property bool isFavorited: !notInstalled && !!root.favoriteMap[modelData.id]
                    readonly property bool hasCover: modelData.coverUrl !== ""

                    width: root.cardWidth
                    height: root.cardHeight
                    radius: 10
                    color: notInstalled
                      ? (cardHover.hovered ? "#FEF3C7" : "#FFFBF2")
                      : (isSelected
                        ? "#FFF5F8"
                        : (cardHover.hovered ? "#F6F6F9" : "#FFFFFF"))
                    border.color: notInstalled
                      ? (cardHover.hovered ? "#D97706" : "#F2C97D")
                      : (isSelected
                        ? "#E81A62"
                        : (cardHover.hovered ? "#C6C6CE" : "#E4E4E8"))
                    border.width: isSelected ? 2 : 1

                    Behavior on color {
                      ColorAnimation { duration: 140; easing.type: Easing.OutQuad }
                    }
                    Behavior on border.color {
                      ColorAnimation { duration: 140; easing.type: Easing.OutQuad }
                    }

                    Item {
                      id: coverLayer
                      visible: modeCard.hasCover
                      anchors.fill: parent
                      anchors.margins: modeCard.isSelected ? 2 : 1

                      Rectangle {
                        id: coverMask
                        width: Math.max(1, parent.width * 2)
                        height: Math.max(1, parent.height * 2)
                        radius: (modeCard.isSelected ? 8 : 9) * 2
                        color: "#FFFFFF"
                        antialiasing: true
                        visible: false
                      }

                      Item {
                        id: coverSource
                        width: Math.max(1, parent.width * 2)
                        height: Math.max(1, parent.height * 2)
                        clip: true
                        visible: false

                        Item {
                          anchors.top: parent.top
                          anchors.bottom: parent.bottom
                          anchors.right: parent.right
                          width: parent.width * 0.62
                          clip: true

                          Image {
                            anchors.fill: parent
                            source: modeCard.modelData.coverUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            mipmap: true
                            opacity: status === Image.Ready ? 1.0 : 0.0
                            scale: cardHover.hovered ? 1.06 : 1.0

                            Behavior on opacity {
                              NumberAnimation { duration: 180; easing.type: Easing.OutQuad }
                            }
                            Behavior on scale {
                              NumberAnimation { duration: 220; easing.type: Easing.OutQuad }
                            }
                          }
                        }

                        Rectangle {
                          anchors.fill: parent
                          gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop {
                              position: 0.0
                              color: modeCard.isSelected ? "#FFF5F8" : (cardHover.hovered ? "#F6F6F9" : "#FFFFFF")
                            }
                            GradientStop {
                              position: 0.39
                              color: modeCard.isSelected ? "#FFF5F8" : (cardHover.hovered ? "#F6F6F9" : "#FFFFFF")
                            }
                            GradientStop {
                              position: 0.54
                              color: modeCard.isSelected ? "#D4FFF5F8" : (cardHover.hovered ? "#C8F6F6F9" : "#D4FFFFFF")
                            }
                            GradientStop {
                              position: 0.70
                              color: modeCard.isSelected ? "#52FFF5F8" : (cardHover.hovered ? "#2EF6F6F9" : "#44FFFFFF")
                            }
                            GradientStop {
                              position: 0.86
                              color: modeCard.isSelected ? "#26FFF5F8" : (cardHover.hovered ? "#08F6F6F9" : "#14FFFFFF")
                            }
                            GradientStop {
                              position: 1.0
                              color: modeCard.isSelected ? "#1CFFF5F8" : (cardHover.hovered ? "#00F6F6F9" : "#08FFFFFF")
                            }
                          }
                        }
                      }

                      OpacityMask {
                        anchors.fill: parent
                        source: modeCard.hasCover ? coverSource : null
                        maskSource: modeCard.hasCover ? coverMask : null
                      }
                    }

                    HoverHandler {
                      id: cardHover
                      enabled: !root.rulesPreviewOpen && !root.playerFilterOpen
                    }

                    Rectangle {
                      visible: modeCard.isSelected
                      x: 5
                      y: 12
                      width: 3
                      height: parent.height - 24
                      radius: 1.5
                      color: "#E81A62"
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        searchInput.focus = false;
                        playerFilterOpen = false;
                        if (modeCard.notInstalled) {
                          PackSync.promptMissingPacks({
                            reason: "select_mode",
                            gameMode: modeCard.modelData.id,
                            packs: PackSync.requiredPacksForMode(modeCard.modelData.id),
                          });
                        } else {
                          root.selectMode(modeCard.modelData.id);
                        }
                      }
                    }

                    ColumnLayout {
                      anchors.fill: parent
                      anchors.leftMargin: modeCard.isSelected ? 14 : 12
                      anchors.rightMargin: 10
                      anchors.topMargin: 9
                      anchors.bottomMargin: 9
                      spacing: 3

                      RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                          Layout.fillWidth: true
                          text: modeCard.modelData.title
                          textFormat: Text.PlainText
                          font.pixelSize: 15
                          font.bold: modeCard.isSelected || modeCard.modelData.isBoardGame
                          color: modeCard.isSelected ? "#B5124B" : "#1D1D1F"
                          elide: Text.ElideRight
                        }

                        Item {
                          id: starBtn
                          visible: !modeCard.notInstalled
                          Layout.preferredWidth: 24
                          Layout.preferredHeight: 24

                          Rectangle {
                            anchors.fill: parent
                            radius: modeCard.hasCover ? 12 : 6
                            color: {
                              if (modeCard.hasCover) {
                                return starHover.hovered ? "#F5FFFFFF" : "#D6FFFFFF";
                              }
                              return starHover.hovered ? "#14000000" : "transparent";
                            }
                            border.color: modeCard.hasCover ? "#22000000" : "transparent"
                            border.width: modeCard.hasCover ? 1 : 0
                          }

                          Image {
                            anchors.centerIn: parent
                            width: 14
                            height: 14
                            sourceSize: Qt.size(28, 28)
                            source: Cpp.path + (modeCard.isFavorited
                              ? "/image/symbolic/status/starred-symbolic.svg"
                              : "/image/symbolic/status/non-starred-symbolic.svg")
                            opacity: {
                              if (modeCard.isFavorited) return 1.0;
                              if (starHover.hovered) return 0.85;
                              if (cardHover.hovered) return 0.62;
                              if (modeCard.hasCover) return 0.45;
                              if (modeCard.isSelected) return 0.36;
                              return 0.16;
                            }
                            Behavior on opacity {
                              NumberAnimation { duration: 130 }
                            }
                            layer.enabled: modeCard.isFavorited
                            layer.effect: ColorOverlay { color: "#E59A00" }
                          }

                          HoverHandler {
                            id: starHover
                            enabled: !root.rulesPreviewOpen && !root.playerFilterOpen
                          }
                          MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                              searchInput.focus = false;
                              playerFilterOpen = false;
                              root.toggleFavorite(modeCard.modelData.id);
                            }
                          }
                        }
                      }

                      Text {
                        Layout.fillWidth: true
                        Layout.rightMargin: modeCard.hasCover ? Math.round(modeCard.width * 0.34) : 0
                        text: modeCard.modelData.summary !== ""
                          ? modeCard.modelData.summary
                          : (modeCard.modelData.showPkgTag ? modeCard.modelData.pkgTitle : "")
                        textFormat: Text.PlainText
                        visible: text !== ""
                        font.pixelSize: 12
                        color: modeCard.isSelected ? "#8C4860" : (modeCard.hasCover ? "#52525B" : "#71717A")
                        elide: Text.ElideRight
                      }

                      Item { Layout.fillHeight: true }

                      RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                          Layout.preferredHeight: 20
                          Layout.preferredWidth: playerTagTxt.implicitWidth + 12
                          radius: 6
                          color: modeCard.isSelected ? "#FCE4EC" : (modeCard.hasCover ? "#EBFFFFFF" : "#F1F1F4")
                          border.color: modeCard.hasCover && !modeCard.isSelected ? "#18000000" : "transparent"
                          border.width: modeCard.hasCover && !modeCard.isSelected ? 1 : 0

                          Text {
                            id: playerTagTxt
                            anchors.centerIn: parent
                            text: modeCard.modelData.playersLabel
                            font.pixelSize: 11
                            font.bold: modeCard.isSelected
                            color: modeCard.isSelected ? "#B5124B" : "#52525B"
                          }
                        }

                        Text {
                          visible: modeCard.modelData.showPkgTag && modeCard.modelData.summary !== ""
                          Layout.fillWidth: true
                          text: modeCard.modelData.pkgTitle
                          textFormat: Text.PlainText
                          font.pixelSize: 11
                          color: "#8E8E93"
                          elide: Text.ElideRight
                        }

                        Item {
                          visible: !(modeCard.modelData.showPkgTag && modeCard.modelData.summary !== "")
                          Layout.fillWidth: true
                        }

                        Rectangle {
                          visible: modeCard.notInstalled
                          Layout.preferredHeight: 20
                          Layout.preferredWidth: notInstTxt.implicitWidth + 12
                          radius: 10
                          color: "#FEF3C7"
                          border.color: "#F59E0B"
                          border.width: 1

                          Text {
                            id: notInstTxt
                            anchors.centerIn: parent
                            text: PackSync.tr("PackSyncNotInstalledTag")
                            font.pixelSize: 10
                            font.bold: true
                            color: "#B45309"
                          }
                        }

                        Rectangle {
                          visible: modeCard.isSelected
                          Layout.preferredHeight: 20
                          Layout.preferredWidth: selectedRow.implicitWidth + (modeCard.hasCover ? 10 : 0)
                          radius: 10
                          color: modeCard.hasCover ? "#F0FFF5F8" : "transparent"
                          border.color: modeCard.hasCover ? "#F2BDD0" : "transparent"
                          border.width: modeCard.hasCover ? 1 : 0

                          Row {
                            id: selectedRow
                            anchors.centerIn: parent
                            spacing: 3

                            Rectangle {
                              width: 15
                              height: 15
                              radius: 7.5
                              color: "#E81A62"
                              anchors.verticalCenter: parent.verticalCenter

                              Image {
                                anchors.centerIn: parent
                                width: 10
                                height: 10
                                sourceSize: Qt.size(20, 20)
                                source: Cpp.path + "/image/symbolic/actions/object-select-symbolic.svg"
                                layer.enabled: modeCard.isSelected
                                layer.effect: ColorOverlay { color: "#FFFFFF" }
                              }
                            }

                            Text {
                              text: Lua.tr("ModeSelected")
                              font.pixelSize: 11
                              font.bold: true
                              color: "#C2185B"
                              anchors.verticalCenter: parent.verticalCenter
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      ColumnLayout {
        anchors.centerIn: parent
        spacing: 10
        visible: root.visibleSections.length === 0

        Image {
          Layout.alignment: Qt.AlignHCenter
          Layout.preferredWidth: 32
          Layout.preferredHeight: 32
          sourceSize: Qt.size(64, 64)
          opacity: 0.35
          source: Cpp.path + (root.onlyFavorites && root.searchText.trim() === "" && root.selectedPlayerCount === 0
            ? "/image/symbolic/status/non-starred-symbolic.svg"
            : "/image/symbolic/actions/system-search-symbolic.svg")
        }

        Text {
          Layout.alignment: Qt.AlignHCenter
          text: (root.onlyFavorites && root.searchText.trim() === "" && root.selectedPlayerCount === 0)
            ? Lua.tr("No favorite game modes yet")
            : Lua.tr("No matching game modes")
          font.pixelSize: 15
          font.bold: true
          color: "#52525B"
        }

        Text {
          Layout.alignment: Qt.AlignHCenter
          visible: root.onlyFavorites && root.searchText.trim() === "" && root.selectedPlayerCount === 0
          text: Lua.tr("Click the star on any card to pin your favorites")
          font.pixelSize: 12
          color: "#8E8E93"
        }

        Rectangle {
          visible: root.hasActiveFilters
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: 4
          Layout.preferredHeight: 30
          Layout.preferredWidth: resetTxt.implicitWidth + 24
          radius: 7
          color: resetHover.hovered ? "#DFDFE6" : "#EAEAEF"

          Text {
            id: resetTxt
            anchors.centerIn: parent
            text: Lua.tr("Reset Filters")
            font.pixelSize: 13
            font.bold: true
            color: "#3F3F46"
          }

          HoverHandler { id: resetHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.resetFilters()
          }
        }
      }
    }

    Rectangle {
      id: summaryBar
      visible: root.selectedModeObj !== null
      Layout.fillWidth: true
      Layout.preferredHeight: 44
      radius: 10
      color: "#FFFFFF"
      border.color: "#E4E4E8"
      border.width: 1

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 10
        spacing: 8

        Rectangle {
          visible: !root.selectedModeObj || root.selectedModeObj.coverUrl === ""
          Layout.preferredWidth: 8
          Layout.preferredHeight: 8
          radius: 4
          color: "#E81A62"
        }

        Item {
          id: summaryThumbWrap
          visible: root.selectedModeObj !== null && root.selectedModeObj.coverUrl !== ""
          Layout.preferredWidth: 38
          Layout.preferredHeight: 24

          Rectangle {
            id: summaryThumbMask
            width: Math.max(1, parent.width * 2)
            height: Math.max(1, parent.height * 2)
            radius: 10
            color: "#FFFFFF"
            antialiasing: true
            visible: false
          }

          Image {
            id: summaryThumb
            width: Math.max(1, parent.width * 2)
            height: Math.max(1, parent.height * 2)
            source: root.selectedModeObj ? root.selectedModeObj.coverUrl : ""
            fillMode: Image.PreserveAspectCrop
            clip: true
            asynchronous: true
            smooth: true
            mipmap: true
            visible: false
          }

          OpacityMask {
            anchors.fill: parent
            source: summaryThumbWrap.visible ? summaryThumb : null
            maskSource: summaryThumbWrap.visible ? summaryThumbMask : null
          }

          Rectangle {
            anchors.fill: parent
            radius: 5
            color: "transparent"
            border.color: "#33000000"
            border.width: 1
          }
        }

        Text {
          text: Lua.tr("Current Selection")
          font.pixelSize: 12
          color: "#8E8E93"
        }

        Text {
          text: root.selectedModeObj ? root.selectedModeObj.title : ""
          textFormat: Text.PlainText
          font.pixelSize: 14
          font.bold: true
          color: "#1D1D1F"
          elide: Text.ElideRight
          Layout.maximumWidth: summaryBar.width * 0.36
        }

        Rectangle {
          visible: root.selectedModeObj !== null
          Layout.preferredHeight: 22
          Layout.preferredWidth: sumPlayerTxt.implicitWidth + 12
          radius: 6
          color: "#FCE4EC"

          Text {
            id: sumPlayerTxt
            anchors.centerIn: parent
            text: root.selectedModeObj ? root.selectedModeObj.playersLabel : ""
            font.pixelSize: 12
            font.bold: true
            color: "#B5124B"
          }
        }

        Rectangle {
          visible: root.selectedModeObj !== null && !root.selectedModeObj.supportsAi
          Layout.preferredHeight: 22
          Layout.preferredWidth: noAiTxt.implicitWidth + 12
          radius: 6
          color: "#F1F1F4"

          Text {
            id: noAiTxt
            anchors.centerIn: parent
            text: Lua.tr("No AI")
            font.pixelSize: 11
            color: "#71717A"
          }
        }

        Text {
          visible: root.selectedModeObj !== null && root.selectedModeObj.showPkgTag
          text: root.selectedModeObj ? root.selectedModeObj.pkgTitle : ""
          textFormat: Text.PlainText
          font.pixelSize: 12
          color: "#8E8E93"
          elide: Text.ElideRight
          Layout.fillWidth: true
        }

        Item {
          visible: !(root.selectedModeObj !== null && root.selectedModeObj.showPkgTag)
          Layout.fillWidth: true
        }

        Rectangle {
          visible: root.selectedModeObj !== null && root.selectedModeObj.hasDesc
          Layout.preferredHeight: 28
          Layout.preferredWidth: rulesBtnInner.implicitWidth + 18
          radius: 7
          color: rulesBtnHover.hovered ? "#E2E2E8" : "#F1F1F4"

          Behavior on color {
            ColorAnimation { duration: 130 }
          }

          Row {
            id: rulesBtnInner
            anchors.centerIn: parent
            spacing: 5

            Image {
              width: 13
              height: 13
              anchors.verticalCenter: parent.verticalCenter
              sourceSize: Qt.size(26, 26)
              source: Cpp.path + "/image/symbolic/status/dialog-information-symbolic.svg"
              opacity: 0.7
            }

            Text {
              text: Lua.tr("View Rules")
              font.pixelSize: 12
              font.bold: true
              color: "#3F3F46"
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          HoverHandler { id: rulesBtnHover }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openRulesPreview()
          }
        }
      }
    }
  }

  Item {
    anchors.fill: parent
    visible: root.playerFilterOpen
    z: 50

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: root.playerFilterOpen = false
    }

    Rectangle {
      id: playerDropdown
      x: root.playerDropdownX
      y: root.playerDropdownY
      width: 128
      height: playerOptsCol.implicitHeight + 10
      radius: 9
      color: "#FFFFFF"
      border.color: "#D4D4DC"
      border.width: 1

      Rectangle {
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: -2
        z: -1
        radius: parent.radius
        color: "#18000000"
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
      }

      Column {
        id: playerOptsCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 5
        spacing: 2

        Repeater {
          model: [
            { value: 0, label: Lua.tr("Any players") },
            { value: 1, label: Lua.tr("ModePlayersExact").arg(1) },
            { value: 2, label: Lua.tr("ModePlayersExact").arg(2) },
            { value: 3, label: Lua.tr("ModePlayersExact").arg(3) },
            { value: 4, label: Lua.tr("ModePlayersExact").arg(4) },
            { value: 5, label: Lua.tr("ModePlayersExact").arg(5) },
            { value: 6, label: Lua.tr("ModePlayersExact").arg(6) },
            { value: 7, label: Lua.tr("ModePlayersPlus").arg(7) },
          ]

          delegate: Rectangle {
            id: optRow
            required property var modelData
            readonly property bool active: root.selectedPlayerCount === modelData.value

            width: playerOptsCol.width
            height: 28
            radius: 6
            color: active ? "#FFF0F5" : (optHover.hovered ? "#F3F3F6" : "transparent")

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 10
              anchors.rightMargin: 8

              Text {
                Layout.fillWidth: true
                text: optRow.modelData.label
                font.pixelSize: 13
                font.bold: optRow.active
                color: optRow.active ? "#B5124B" : "#27272A"
              }

              Image {
                visible: optRow.active
                Layout.preferredWidth: 12
                Layout.preferredHeight: 12
                sourceSize: Qt.size(24, 24)
                source: Cpp.path + "/image/symbolic/actions/object-select-symbolic.svg"
                layer.enabled: optRow.active
                layer.effect: ColorOverlay { color: "#E81A62" }
              }
            }

            HoverHandler { id: optHover }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.selectedPlayerCount = optRow.modelData.value;
                root.playerFilterOpen = false;
                root.rebuildSections();
                modeFlickable.contentY = 0;
              }
            }
          }
        }
      }
    }
  }

  Item {
    id: rulesOverlay
    anchors.fill: parent
    anchors.topMargin: 8
    anchors.rightMargin: 16
    anchors.bottomMargin: 4
    visible: opacity > 0.01
    opacity: root.rulesPreviewOpen ? 1.0 : 0.0
    z: 100

    Keys.onEscapePressed: (event) => {
      if (root.rulesPreviewOpen) {
        root.rulesPreviewOpen = false;
        event.accepted = true;
      }
    }

    Rectangle {
      anchors.fill: parent
      radius: 10
      color: "#55000000"
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: root.rulesPreviewOpen = false
    }

    Rectangle {
      id: rulesSheet
      width: Math.min(parent.width - 36, 620)
      height: Math.min(parent.height - 28, 460)
      anchors.centerIn: parent
      radius: 12
      color: "#FFFFFF"
      border.color: "#DCDCE2"
      border.width: 1

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
      }

      ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: 50
          Layout.leftMargin: 18
          Layout.rightMargin: 12
          spacing: 10

          Item {
            id: sheetThumbWrap
            visible: root.selectedModeObj !== null && root.selectedModeObj.coverUrl !== ""
            Layout.preferredWidth: 46
            Layout.preferredHeight: 28

            Rectangle {
              id: sheetThumbMask
              width: Math.max(1, parent.width * 2)
              height: Math.max(1, parent.height * 2)
              radius: 12
              color: "#FFFFFF"
              antialiasing: true
              visible: false
            }

            Image {
              id: sheetThumb
              width: Math.max(1, parent.width * 2)
              height: Math.max(1, parent.height * 2)
              source: root.selectedModeObj ? root.selectedModeObj.coverUrl : ""
              fillMode: Image.PreserveAspectCrop
              clip: true
              asynchronous: true
              smooth: true
              mipmap: true
              visible: false
            }

            OpacityMask {
              anchors.fill: parent
              source: root.rulesPreviewOpen && sheetThumbWrap.visible ? sheetThumb : null
              maskSource: root.rulesPreviewOpen && sheetThumbWrap.visible ? sheetThumbMask : null
            }

            Rectangle {
              anchors.fill: parent
              radius: 6
              color: "transparent"
              border.color: "#22000000"
              border.width: 1
            }
          }

          Text {
            text: root.selectedModeObj ? root.selectedModeObj.title : Lua.tr("Mode Rules")
            textFormat: Text.PlainText
            font.pixelSize: 17
            font.bold: true
            color: "#1D1D1F"
            elide: Text.ElideRight
            Layout.maximumWidth: rulesSheet.width * 0.55
          }

          Rectangle {
            visible: root.selectedModeObj !== null
            Layout.preferredHeight: 22
            Layout.preferredWidth: sheetPlayerTxt.implicitWidth + 12
            radius: 6
            color: "#FCE4EC"

            Text {
              id: sheetPlayerTxt
              anchors.centerIn: parent
              text: root.selectedModeObj ? root.selectedModeObj.playersLabel : ""
              font.pixelSize: 12
              font.bold: true
              color: "#B5124B"
            }
          }

          Item { Layout.fillWidth: true }

          Rectangle {
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            radius: 15
            color: closeSheetHover.hovered ? "#EAEAEF" : "transparent"

            Text {
              anchors.centerIn: parent
              text: "×"
              font.pixelSize: 20
              color: "#52525B"
            }

            HoverHandler { id: closeSheetHover }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.rulesPreviewOpen = false
            }
          }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 1
          color: "#EBEBEF"
        }

        Flickable {
          id: rulesFlickable
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.margins: 16
          clip: true
          flickableDirection: Flickable.VerticalFlick
          boundsBehavior: Flickable.StopAtBounds
          contentWidth: width
          contentHeight: rulesDescText.implicitHeight + 12

          ScrollBar.vertical: W.CommonScrollBar {}

          Text {
            id: rulesDescText
            width: Math.max(100, rulesFlickable.width - 14)
            text: root.previewMarkdown
            textFormat: Text.MarkdownText
            wrapMode: Text.WordWrap
            font.pixelSize: 14
            lineHeight: 1.35
            color: "#27272A"
            onLinkActivated: (link) => Qt.openUrlExternally(link)
          }
        }
      }
    }
  }

  Component.onCompleted: {
    const rawModes = Lua.fn(`function()
      local function firstSummaryLine(raw)
        if type(raw) ~= "string" or raw == "" then return "" end
        for line in raw:gmatch("[^\\r\\n]+") do
          local trimmed = line:match("^%s*(.-)%s*$")
          if trimmed ~= ""
            and not trimmed:match("^#+%s*")
            and not trimmed:match("^[%-%_%*%s=]+$")
            and not trimmed:match("^|")
            and not trimmed:match("^!%[") then
            return trimmed
          end
        end
        return ""
      end

      local ret = {}
      for _, pkgName in ipairs(Fk.package_names) do
        local pkg = Fk.packages[pkgName]
        if pkg and pkg.game_modes and #pkg.game_modes > 0 then
          local pkgTitle = Fk:translate(pkgName)
          for _, v in ipairs(pkg.game_modes) do
            local bg = Fk:getBoardGame(v.name)
            local bgName = (bg and bg.name) or v.game_name or "lunarltk"
            local descKey = ":" .. v.name
            local rawDesc = Fk:translate(descKey)
            local hasDesc = (type(rawDesc) == "string" and rawDesc ~= "" and rawDesc ~= descKey)
            table.insert(ret, {
              name = v.name,
              title = Fk:translate(v.name),
              pkgName = pkgName,
              extensionName = pkg.extensionName or pkgName,
              pkgTitle = pkgTitle,
              boardgame = bgName,
              boardgameTitle = Fk:translate(bgName),
              minPlayer = v.minPlayer or 1,
              maxPlayer = v.maxPlayer or 10,
              playerNums = v.playerNums,
              maxComp = v.maxComp or -1,
              hasDesc = hasDesc,
              summary = hasDesc and firstSummaryLine(rawDesc) or "",
            })
          end
        end
      end
      return ret
    end`)() ?? [];

    const modes = [];
    let ltkCnt = 0;
    let bgCnt = 0;
    let hasPreferred = false;
    let hasRoleMode = false;

    for (let i = 0; i < rawModes.length; i++) {
      const m = rawModes[i];
      const titlePlain = stripHtmlTags(m.title) || m.name;
      const pkgPlain = stripHtmlTags(m.pkgTitle) || m.pkgName;
      const bgPlain = stripHtmlTags(m.boardgameTitle) || m.boardgame;
      const summaryPlain = stripSummaryMarkup(m.summary);
      const isBoardGame = (m.boardgame !== "lunarltk");
      const showPkgTag = pkgPlain !== "" && pkgPlain.toLowerCase() !== titlePlain.toLowerCase();
      const coverUrl = resolveModeCover(m.extensionName || m.pkgName, m.name, m.boardgame);

      if (isBoardGame) bgCnt++;
      else ltkCnt++;

      if (m.name === Config.preferedMode) hasPreferred = true;
      if (m.name === "aaa_role_mode") hasRoleMode = true;

      modes.push({
        id: m.name,
        title: titlePlain,
        pkgName: m.pkgName,
        extensionName: m.extensionName || m.pkgName,
        pkgTitle: pkgPlain,
        showPkgTag,
        boardgame: m.boardgame,
        isBoardGame,
        coverUrl,
        minPlayer: m.minPlayer,
        maxPlayer: m.maxPlayer,
        playerNums: m.playerNums,
        playersLabel: formatPlayerCount(m.minPlayer, m.maxPlayer, m.playerNums),
        supportsAi: m.maxComp !== 0,
        hasDesc: !!m.hasDesc,
        summary: summaryPlain,
        notInstalled: false,
        searchBlob: [
          titlePlain,
          m.name,
          pkgPlain,
          m.pkgName,
          bgPlain,
          m.boardgame,
          summaryPlain,
        ].join(" ").toLowerCase(),
      });
    }

    loadedModes = modes;
    rebuildAllModes();

    const available = root.allModes;
    const hasValidPreferred = available.some(m => m.id === Config.preferedMode && !m.notInstalled);
    const hasValidRoleMode = available.some(m => m.id === "aaa_role_mode" && !m.notInstalled);
    if (hasValidPreferred) {
      gameMode = Config.preferedMode;
    } else if (hasValidRoleMode) {
      gameMode = "aaa_role_mode";
      Config.preferedMode = "aaa_role_mode";
    } else {
      const firstReady = available.find(m => !m.notInstalled) || available[0];
      if (firstReady) {
        gameMode = firstReady.id;
        Config.preferedMode = firstReady.id;
      } else {
        gameMode = Config.preferedMode;
      }
    }
  }
}
