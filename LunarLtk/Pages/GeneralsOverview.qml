pragma ComponentBehavior: Bound
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import Fk
import Fk.Components.Common
import Fk.Widgets as W

import LunarLtk
import LunarLtk.Components

W.PageBase {
  id: root
  property var generals: []
  property bool recent: false
  readonly property var updateGroup: Config.generalUpdates[updates.currentIndex]
  readonly property var displayed: recent ? (updateGroup?.names ?? []) : generals
  onDisplayedChanged: gridView.positionViewAtBeginning()

  component UpdateDot: Rectangle {
    anchors.top: parent.top; anchors.right: parent.right
    anchors.margins: 4
    width: 10; height: 10; radius: 5
    color: "#e5484d"; border.color: "white"; z: 3
  }

  property bool loaded: false
  property int stat: 0 // 0=normal 1=banPkg 2=banChara

  Rectangle {
    id: listBg
    width: 260
    anchors.top: searchBar.bottom
    anchors.bottom: parent.bottom
    color: "snow"
    topLeftRadius: 0
    topRightRadius: 0
    bottomLeftRadius: 6
    bottomRightRadius: 6
  }

  Rectangle {
    id: recentButton
    width: 130; height: 36
    anchors.top: searchBar.bottom
    anchors.topMargin: 4
    anchors.left: listBg.left
    color: root.recent ? "snow" : "#815f32"
    enabled: root.stat === 0
    Text {
      anchors.centerIn: parent
      text: "最近上新"
      color: root.recent ? "#815f32" : "white"
      font.bold: true
    }
    UpdateDot { visible: Config.hasGeneralUpdates }
    W.TapHandler {
      onTapped: {
        root.recent = true;
        updates.currentIndex = updates.count ? 0 : -1;
        gridView.positionViewAtBeginning();
      }
    }
  }

  Rectangle {
    id: searchBar
    width: listBg.width
    anchors.left: listBg.left
    y: 8
    height: bar.height
    color: root.stat === 0 ? "#5cb3cc" : "#869d9d"
    Behavior on color { ColorAnimation { duration: 200 } }
    topLeftRadius: 6
    topRightRadius: 6
    bottomLeftRadius: 0
    bottomRightRadius: 0

    TextField {
      id: searchField
      anchors.fill: parent
      anchors.margins: 4
      clip: true
      leftPadding: 5
      rightPadding: 5
      placeholderText: qsTr("搜索")
      onTextChanged: searchPackage()
      onAccepted: searchPackage()

      ToolButton {
        text: "🔍"
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        font.pixelSize: 20
        enabled: searchField.text !== ""
        onClicked: searchPackage()
      }
    }
  }

  ListView {
    id: updates
    visible: root.recent
    anchors.fill: pkgList
    clip: true
    model: Config.generalUpdates
    onModelChanged: currentIndex = Config.generalUpdates.length ? 0 : -1
    delegate: Rectangle {
      required property var modelData
      required property int index
      width: updates.width; height: 56
      color: ListView.isCurrentItem ? "#ffedbc" : "transparent"
      radius: 5
      Column {
        anchors.centerIn: parent
        spacing: 2
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: modelData.date
          color: "#655443"; font.pixelSize: 14
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: modelData.label + " (" + modelData.names.length + ")"
          color: "#392819"; font.pixelSize: 16; font.bold: true
        }
      }
      UpdateDot {
        visible: modelData.names.some(id => Config.unreadGenerals[modelData.prefix + id])
      }
      W.TapHandler { onTapped: updates.currentIndex = parent.index }
    }
  }

  ListView {
    id: modList // 大包
    width: 130
    anchors.top: recentButton.bottom
    anchors.topMargin: 4
    anchors.bottom: listBg.bottom
    anchors.bottomMargin: 4
    anchors.left: listBg.left
    clip: true
    model: ListModel {
      id: mods
    }

    Rectangle {
      anchors.fill: parent
      color: "#A48959"
      z: -1
    }

    highlight: Rectangle { color: root.recent ? "transparent" : "snow" }
    highlightMoveDuration: 500

    delegate: Item {
      required property string name
      required property int index
      width: modList.width
      height: 40

      Text {
        text: Lua.tr(parent.name)
        color: !root.recent && modList.currentIndex === parent.index ? "black" : "white"
        anchors.centerIn: parent
      }

      W.TapHandler {
        onTapped: {
          root.recent = false;
          modList.currentIndex = parent.index;
        }
      }
    }
  }

  ListView {
    id: pkgList // 小包

    visible: !root.recent
    width: 130
    anchors.top: searchBar.bottom
    anchors.topMargin: 4
    anchors.bottom: listBg.bottom
    anchors.bottomMargin: 4
    anchors.left: modList.right

    clip: true
    model: JSON.parse(mods.get(modList.currentIndex)?.pkgs ?? "[]")

    highlight: Rectangle { color: "#FFCC3F"; radius: 5; scale: 0.8 }
    highlightMoveDuration: 500

    delegate: Item {
      width: pkgList.width
      height: 40
      required property string modelData
      required property int index

      Text {
        text: Lua.tr(parent.modelData)
        color: !Config.curScheme.banPkg[parent.modelData] ? "black" : "grey"
        Behavior on color { ColorAnimation { duration: 200 } }
        anchors.centerIn: parent
      }

      Image {
        source: Cpp.path + "/image/button/skill/locked.png"
        opacity: !Config.curScheme.banPkg[parent.modelData] ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 200 } }
        anchors.centerIn: parent
        scale: 0.8
      }

      W.TapHandler {
        onTapped: {
          if (root.stat === 1) {
            const name = parent.modelData;
            let s = Config.curScheme;
            if (s.banPkg[name]) {
              delete s.banPkg[name];
              delete s.normalPkg[name];
            } else {
              delete s.normalPkg[name];
              s.banPkg[name] = [];
            }
            Config.curSchemeChanged();
          } else {
            pkgList.currentIndex = parent.index;
          }
        }
      }
    }

    onCurrentIndexChanged: { vanishAnim.start(); }
  }

  ToolBar {
    id: bar
    width: root.width - listBg.width - 16
    anchors.left: listBg.right
    anchors.leftMargin: 8
    y: 8

    background: Rectangle {
      color: root.stat === 0 ? "#5cb3cc" : "#869d9d"
      Behavior on color { ColorAnimation { duration: 200 } }
    }

    RowLayout {
      anchors.fill: parent
      Item { Layout.preferredWidth: 20 }

      Label {
        text: {
          switch (root.stat) {
            case 0: return root.recent ? "最近上新" : Lua.tr("Generals Overview");
            case 1: return Lua.tr("$BanPkgHelp");
            case 2: return Lua.tr("$BanCharaHelp");
          }
        }
        elide: Label.ElideLeft
        verticalAlignment: Qt.AlignVCenter
        font.pixelSize: 28
      }

      Rectangle {
        visible: root.stat !== 0
        radius: 6
        color: Config.usingCloudScheme ? "#1e5b88" : "#3d5467"
        implicitWidth: editingSchemeTxt.implicitWidth + 16
        implicitHeight: 28
        Text {
          id: editingSchemeTxt
          anchors.centerIn: parent
          font.pixelSize: 13
          color: "#ffffff"
          text: Config.usingCloudScheme
            ? (Lua.tr("Editing Cloud Slot") + " " + Config.currentCloudSlot +
               (Config.curScheme?.name ? "：" + Config.curScheme.name : ""))
            : (Lua.tr("Editing Local Scheme") + "：" +
               (Config.curScheme?.name || (Lua.tr("List") + (Config.currentDisableIdx + 1))))
        }
      }

      Item { Layout.fillWidth: true }

      ToolButton {
        visible: root.recent
        enabled: Config.hasGeneralUpdates
        text: "一键已读"
        font.pixelSize: 20
        onClicked: Config.readGeneralUpdate()
      }

      TextField {
        visible: !root.recent
        id: word
        clip: true
        leftPadding: 5
        rightPadding: 5
        focus: true
        onEditingFinished: {
          if (text !== "") {
            pkgList.currentIndex = 0;
            vanishAnim.start();
          }
        }
        ToolButton {
          text: "🔍"
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          font.pixelSize: 20
          enabled: word.text !== ""
          onClicked: {
            pkgList.currentIndex = 0;
            vanishAnim.start();
          }
        }
      }

      ToolButton {
        text: Lua.tr("Filter")
        visible: !root.recent
        font.pixelSize: 20
        onClicked: {
          lobby_dialog.sourceComponent = Qt.createComponent("GeneralFilter.qml");
          lobby_drawer.open();
        }
        onPressAndHold: {
          vanishAnim.start(); // 长按重置
        }
        ToolTip {
          x : parent.width / 2
          y : height
          visible: parent.hovered
          delay: 1500

          contentItem: Text{
            text: Lua.tr("FilterHelp")
            font.pixelSize: 20
            color: "white"
          }
        }
      }

      ToolButton {
        text: Lua.tr("Revert Selection")
        visible: !root.recent
        enabled: root.stat === 2
        font.pixelSize: 20
        onClicked: {
          generals.forEach((g) => {
            root.doBanGeneral(g);
          })
        }
      }

      ToolButton {
        id: banButton
        font.pixelSize: 20
        text: {
          if (root.stat === 2) return Lua.tr("OK");
          return Lua.tr("BanGeneral");
        }
        enabled: root.stat !== 1
        visible: !root.recent && root.parent instanceof StackView
        onClicked: {
          if (root.stat === 0) {
            root.stat = 2;
          } else {
            root.stat = 0;
          }
        }
      }

      ToolButton {
        id: banPkgButton
        font.pixelSize: 20
        text: {
          if (root.stat === 1) return Lua.tr("OK");
          return Lua.tr("BanPackage");
        }
        enabled: root.stat !== 2
        visible: !root.recent && root.parent instanceof StackView
        onClicked: {
          if (root.stat === 0) {
            root.stat = 1;
          } else {
            root.stat = 0;
          }
        }
      }

      ToolButton {
        text: Lua.tr("Quit")
        font.pixelSize: 20
        visible: root.parent instanceof StackView
        onClicked: {
          Config.saveConf();
          if (Config.usingCloudScheme && Config.isCurrentCloudSlotDirty()) {
            const payload = Config.cloneBanScheme(Config.curScheme);
            if (!payload.name) {
              payload.name = Lua.tr("Cloud Slot") + " " + Config.currentCloudSlot;
            }
            Config.saveCloudBanScheme(Config.currentCloudSlot, payload);
          }
          App.quitPage();
        }
      }
    }
  }

  GridView {
    id: gridView
    clip: true
    width: root.width - listBg.width - 16
    height: parent.height - bar.height - 24
    y: 16 + bar.height
    anchors.left: listBg.right
    anchors.leftMargin: 8 + (width % 100) / 2
    cellHeight: 140
    cellWidth: 100
    model: root.displayed

    Label {
      anchors.centerIn: parent
      visible: root.recent && gridView.count === 0
      text: "暂无武将更新"
      font.pixelSize: 20
    }

    delegate: GeneralCardItem {
      id: generalCard
      required property string modelData
      autoBack: false
      dataModel: Ltk.createGeneralCardModel(modelData, {showSkin: true})
      UpdateDot {
        visible: root.recent && !!Config.unreadGenerals[root.updateGroup?.prefix + generalCard.modelData]
      }
      onClicked: {
        if (root.stat === 2) {
          root.doBanGeneral(modelData);
        } else {
          generalDetailLoader.sourceItem = this;
          generalDetailLoader.item.general = modelData;
          generalDetailLoader.item.canSetAvatar = root.parent instanceof StackView;
          generalDetail.open();
          if (root.recent && root.updateGroup) Config.readGeneralUpdate(root.updateGroup.prefix + modelData);
        }
      }

      Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: {
          const s = Config.curScheme;
          const gdata = Ltk.getGeneralData(generalCard.modelData);
          const pack = gdata.package;
          if (s.banPkg[pack]) {
            if (!s.banPkg[pack].includes(generalCard.modelData)) return 0.5;
          } else {
            if (!!s.normalPkg[pack]?.includes(generalCard.modelData)) return 0.5;
          }
          return 0;
        }
        Behavior on opacity {
          NumberAnimation {}
        }
      }

      GlowText {
        id: banText
        visible: {
          const s = Config.curScheme;
          const gdata = Ltk.getGeneralData(generalCard.modelData);
          const pack = gdata.package;
          if (s.banPkg[pack]) {
            return s.banPkg[pack].includes(generalCard.modelData);
          } else {
            return !!s.normalPkg[pack]?.includes(generalCard.modelData);
          }
        }
        text: {
          if (!visible) return '';
          const s = Config.curScheme;
          const gdata = Ltk.getGeneralData(generalCard.modelData);
          const pack = gdata.package;
          if (s.banPkg[pack]) {
            if (s.banPkg[pack].includes(generalCard.modelData)) return Lua.tr('Enable');
          } else {
            if (!!s.normalPkg[pack]?.includes(generalCard.modelData)) return Lua.tr('Prohibit');
          }
        }
        anchors.centerIn: parent
        font.family: Config.li2Name
        color: "#E4D5A0"
        font.pixelSize: 36
        font.weight: Font.Medium
        glow.color: "black"
        glow.spread: 0.3
        glow.radius: 5
      }
    }

    footer: Item {
      width: parent.width
      height: 40
      Label {
        text: "共" + gridView.count + "个武将"
        font.pixelSize: 20
        anchors.horizontalCenter: parent.horizontalCenter
        horizontalAlignment: Text.AlignHCenter
        font.family: Config.libianName
        color: "lightgrey"
      }
    }
  }

  ParallelAnimation {
    id: vanishAnim
    property bool filtering: false
    property var filter
    PropertyAnimation {
      target: gridView
      property: "opacity"
      to: 0
      duration: 150
      easing.type: Easing.InOutQuad
    }
    PropertyAnimation {
      target: gridView
      property: "y"
      to: 36 + bar.height
      duration: 150
      easing.type: Easing.InOutQuad
    }
    onFinished: {
      if (filtering) {
        generals = Ltk.filterAllGenerals(filter);
        filtering = false;
      } else if (word.text !== "") {
        generals = Ltk.searchAllGenerals(word.text);
      } else {
        generals = Ltk.searchGenerals(
        pkgList.model[pkgList.currentIndex], word.text);
      }
      word.text = "";
      appearAnim.start();
    }
  }

  SequentialAnimation {
    id: appearAnim
    PauseAnimation { duration: 200 }
    ParallelAnimation {
      PropertyAnimation {
        target: gridView
        property: "opacity"
        to: 1
        duration: 150
        easing.type: Easing.InOutQuad
      }
      PropertyAnimation {
        target: gridView
        property: "y"
        from: 36 + bar.height
        to: 16 + bar.height
        duration: 150
        easing.type: Easing.InOutQuad
      }
    }
  }

  Popup {
    id: generalDetail
    width: Config.winWidth * 0.6
    height: Config.winHeight * 0.8
    anchors.centerIn: parent
    background: Rectangle {
      color: "#F2EEEEEE"
      radius: 5
      border.color: "#A6967A"
      border.width: 1
    }

    onClosed: {
      generalDetailLoader.sourceItem?.dataModel?.refreshSkin()
      generalDetailLoader.sourceItem = null
    }

    Loader {
      id: generalDetailLoader
      width: parent.width / Config.winScale
      height: parent.height / Config.winScale
      anchors.centerIn: parent
      scale: Config.winScale
      source: "GeneralDetailPage.qml"

      property var sourceItem

      onLoaded: {
        item.updateGroup = Qt.binding(() => root.recent ? root.updateGroup : null);
        item.onChangeGeneralDetailInside.connect(function(to_general) {
          generalDetailLoader.item.general = to_general;
          generalDetailLoader.item.canSetAvatar = root.parent instanceof StackView;
          generalDetail.open();
        })
        item.startTryPlay.connect(function() {
          generalDetail.close();
        })
      }
    }
  }

  Popup {
    id: lobby_drawer
    width: Config.winWidth * 0.8
    height: Config.winHeight * 0.85
    anchors.centerIn: parent
    background: Rectangle {
      color: "#EEEEEEEE"
      radius: 5
      border.color: "#A6967A"
      border.width: 1
    }

    Loader {
      id: lobby_dialog
      anchors.centerIn: parent
      width: parent.width / Config.winScale
      height: parent.height / Config.winScale
      scale: Config.winScale
      clip: true
      onSourceChanged: {
        if (item === null)
          return;
        item.finished.connect((data) => {
          sourceComponent = undefined;
          lobby_drawer.close();
          if (data) {
            vanishAnim.filtering = true;
            vanishAnim.filter = data; // 筛选
            vanishAnim.start();
          } else {
            vanishAnim.start(); // 清空
          }
        });
      }
      onSourceComponentChanged: sourceChanged();
    }
  }

  function searchPackage() {
    const kw = searchField.text.trim();
    if (kw === "" || mods.count === 0) return;
    const isAscii = /^[a-z0-9]+$/i.test(kw);
    const lowerKw = kw.toLowerCase();

    for (let mi = 0; mi < mods.count; mi++) {
      const modName = mods.get(mi).name;
      const matched = isAscii
        ? modName.toLowerCase() === lowerKw
        : Lua.tr(modName).toLowerCase().includes(lowerKw);
      if (matched) {
        modList.currentIndex = mi;
        Qt.callLater(() => {
          pkgList.currentIndex = 0;
          vanishAnim.start();
        });
        return;
      }
    }
  }

  function loadPackages() {
    if (loaded) return;
    const modData = Lua.fk.extensions;
    const packs = Ltk.getAllGeneralPack();
    Lua.fk.extension_names.forEach(name => {
      const pkgs = modData[name].filter(p => packs.includes(p)
        && !Config.serverHiddenPacks.includes(p));
      if (pkgs.length > 0)
        mods.append({ name: name, pkgs: JSON.stringify(pkgs) });
    });
    loaded = true;
  }

  function doBanGeneral(name) {
    const s = Config.curScheme;
    const gdata = Ltk.getGeneralData(name);
    const pack = gdata.package;
    let arr;
    if (s.banPkg[pack]) {
      arr = s.banPkg[pack];
    } else {
      if (!s.normalPkg[pack]) {
        s.normalPkg[pack] = [];
      }
      arr = s.normalPkg[pack];
    }
    // TODO: 根据手动全禁/全白名单自动改为禁包
    const idx = arr.indexOf(name);
    if (idx !== -1) {
      arr.splice(idx, 1);
    } else {
      arr.push(name);
    }
    Config.curSchemeChanged();
  }

  Component.onCompleted: {
    loadPackages();
  }
}
