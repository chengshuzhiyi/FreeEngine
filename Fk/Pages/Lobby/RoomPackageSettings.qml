// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Components.Common

import LunarLtk

Flickable {
  id: root
  flickableDirection: Flickable.AutoFlickIfNeeded
  clip: true
  contentHeight: layout.height
  property bool loading: false
  ScrollBar.vertical: ScrollBar {
    parent: root.parent
    anchors.top: root.top
    anchors.right: root.right
    anchors.bottom: root.bottom
  }

  ColumnLayout {
    id: layout
    anchors.top: parent.top
    anchors.topMargin: 8
    width: parent.width - 14

    RowLayout {
      Text {
        text: Lua.tr("General Packages Help")
        font.bold: true
      }
    }

    TabBar {
      id: tabBar
      Layout.fillWidth: true
      TabButton {
        text: Lua.tr("General Packages")
      }
      TabButton {
        text: Lua.tr("Card Packages")
      }
    }

    StackLayout {
      id: stackLayout
      Layout.fillWidth: true
      currentIndex: tabBar.currentIndex

      ColumnLayout {
        id: generalPage
        Layout.fillWidth: true

        RowLayout {
          Text {
            text: Lua.tr("General Packages")
            font.bold: true
          }
          Button {
            text: Lua.tr("Select All")
            onClicked: root.setAllGeneralPacks(true)
          }
          Button {
            text: Lua.tr("Revert Selection")
            onClicked: root.revertGeneralPacks()
          }
        }

        GridLayout {
          columns: 3
          columnSpacing: 16
          rowSpacing: 8

          Repeater {
            id: gpacks
            model: root.generalPackGroups

            ColumnLayout {
              id: gpackCell
              Layout.fillWidth: true
              spacing: 4

              required property var modelData

              RowLayout {
                spacing: 4
                CheckBox {
                  id: groupCheck
                  text: Lua.tr(modelData.extension)
                  readonly property int enabledCount: {
                    let c = 0;
                    const packs = modelData.packs;
                    for (let i = 0; i < packs.length; i++) {
                      if (!Config.curScheme.banPkg.hasOwnProperty(packs[i])) c++;
                    }
                    return c;
                  }
                  checkState: {
                    if (enabledCount === 0) return Qt.Unchecked;
                    if (enabledCount === modelData.packs.length) return Qt.Checked;
                    return Qt.PartiallyChecked;
                  }
                  onClicked: root.toggleExtension(modelData.extension, modelData.packs)
                }
                ToolButton {
                  id: expandBtn
                  Layout.preferredWidth: 32
                  Layout.preferredHeight: 32
                  text: root.expandedGroups[modelData.extension] ? "▲" : "▼"
                  onClicked: root.toggleExpand(modelData.extension)
                }
              }

              GridLayout {
                columns: 2
                visible: root.expandedGroups[modelData.extension] === true
                Layout.leftMargin: 24
                Layout.topMargin: 4

                Repeater {
                  model: modelData.packs

                  CheckBox {
                    required property var modelData
                    text: Lua.tr(modelData)
                    checked: !Config.curScheme.banPkg.hasOwnProperty(modelData)
                    onClicked: root.toggleGeneralPack(modelData, checked)
                  }
                }
              }
            }
          }
        }

        // 服务器有但本地缺失的武将扩展包提示区
        Rectangle {
          visible: Config.serverPackSyncSupported && root.missingGeneralExts.length > 0
          Layout.fillWidth: true
          Layout.topMargin: 12
          implicitHeight: missGenCol.implicitHeight + 20
          radius: 8
          color: "#FFFBEB"
          border.color: "#F59E0B"
          border.width: 1

          ColumnLayout {
            id: missGenCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: 10
            spacing: 8

            Text {
              text: PackSync.tr("PackSyncMissingGeneralPacks") + " (" + root.missingGeneralExts.length + ")"
              font.pixelSize: 13
              font.bold: true
              color: "#92400E"
            }

            Repeater {
              model: root.missingGeneralExts

              RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 3

                  Text {
                    Layout.fillWidth: true
                    text: modelData.title
                      + (modelData.title !== modelData.name ? " (" + modelData.name + ")" : "")
                      + " [" + PackSync.statusLabel(modelData.status) + "]"
                    font.pixelSize: 12
                    font.bold: true
                    color: "#78350F"
                    elide: Text.ElideRight
                  }

                  Text {
                    Layout.fillWidth: true
                    text: modelData.subPacks.join("、")
                      + (modelData.count > 0 ? "（" + PackSync.tr("PackSyncGeneralCount").arg(modelData.count) + "）" : "")
                    font.pixelSize: 11
                    color: "#92400E"
                    wrapMode: Text.WordWrap
                  }
                }

                PackActionButton {
                  visible: modelData.status !== "downloaded"
                  enabled: modelData.status !== "queued" && modelData.status !== "downloading"
                  compact: true
                  primary: true
                  accentColor: modelData.status === "disabled" ? "#7C3AED" : "#D97706"
                  Layout.alignment: Qt.AlignVCenter
                  Layout.preferredWidth: implicitWidth
                  Layout.minimumWidth: implicitWidth
                  Layout.preferredHeight: implicitHeight
                  text: modelData.status === "disabled" ? PackSync.tr("PackSyncEnable")
                    : (modelData.status === "outdated" ? PackSync.tr("PackSyncUpdate") : PackSync.tr("PackSyncBgDownload"))
                  onClicked: PackSync.enqueueDownload([modelData.entry])
                }
              }
            }
          }
        }
      }

      ColumnLayout {
        id: cardPage
        Layout.fillWidth: true

        RowLayout {
          Text {
            text: Lua.tr("Card Packages")
            font.bold: true
          }
          Button {
            text: Lua.tr("Select All")
            onClicked: root.setAllCardPacks(true)
          }
          Button {
            text: Lua.tr("Revert Selection")
            onClicked: root.revertCardPacks()
          }
        }

        GridLayout {
          columns: 4

          Repeater {
            id: cpacks
            model: ListModel {
              id: cpacklist
            }

            CheckBox {
              text: name
              checked: pkg_enabled

              onCheckedChanged: {
                if (loading) return;
                const packs = Config.curScheme.banCardPkg;
                if (checked) {
                  const idx = packs.indexOf(orig_name);
                  if (idx !== -1) packs.splice(idx, 1);
                } else {
                  packs.push(orig_name);
                }
                Ltk.updatePackageEnable(orig_name, checked);
                Config.curSchemeChanged();
              }
            }
          }
        }

        // 服务器有但本地缺失的卡牌扩展包提示区
        Rectangle {
          visible: Config.serverPackSyncSupported && root.missingCardExts.length > 0
          Layout.fillWidth: true
          Layout.topMargin: 12
          implicitHeight: missCardCol.implicitHeight + 20
          radius: 8
          color: "#FFFBEB"
          border.color: "#F59E0B"
          border.width: 1

          ColumnLayout {
            id: missCardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: 10
            spacing: 8

            Text {
              text: PackSync.tr("PackSyncMissingCardPacks") + " (" + root.missingCardExts.length + ")"
              font.pixelSize: 13
              font.bold: true
              color: "#92400E"
            }

            Repeater {
              model: root.missingCardExts

              RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: 3

                  Text {
                    Layout.fillWidth: true
                    text: modelData.title
                      + (modelData.title !== modelData.name ? " (" + modelData.name + ")" : "")
                      + " [" + PackSync.statusLabel(modelData.status) + "]"
                    font.pixelSize: 12
                    font.bold: true
                    color: "#78350F"
                    elide: Text.ElideRight
                  }

                  Text {
                    Layout.fillWidth: true
                    text: modelData.subPacks.join("、")
                      + (modelData.count > 0 ? "（" + PackSync.tr("PackSyncCardCount").arg(modelData.count) + "）" : "")
                    font.pixelSize: 11
                    color: "#92400E"
                    wrapMode: Text.WordWrap
                  }
                }

                PackActionButton {
                  visible: modelData.status !== "downloaded"
                  enabled: modelData.status !== "queued" && modelData.status !== "downloading"
                  compact: true
                  primary: true
                  accentColor: modelData.status === "disabled" ? "#7C3AED" : "#D97706"
                  Layout.alignment: Qt.AlignVCenter
                  Layout.preferredWidth: implicitWidth
                  Layout.minimumWidth: implicitWidth
                  Layout.preferredHeight: implicitHeight
                  text: modelData.status === "disabled" ? PackSync.tr("PackSyncEnable")
                    : (modelData.status === "outdated" ? PackSync.tr("PackSyncUpdate") : PackSync.tr("PackSyncBgDownload"))
                  onClicked: PackSync.enqueueDownload([modelData.entry])
                }
              }
            }
          }
        }
      }
    }
  }

  property var generalPackGroups: []
  property var expandedGroups: ({})
  property var missingGeneralExts: []
  property var missingCardExts: []

  function refreshMissingExts() {
    if (Config.serverPackSyncSupported) {
      missingGeneralExts = PackSync.missingGeneralExtensions();
      missingCardExts = PackSync.missingCardExtensions();
    } else {
      missingGeneralExts = [];
      missingCardExts = [];
    }
  }

  Connections {
    target: PackSync
    function onRevisionChanged() {
      root.refreshLocalPackages();
      root.refreshMissingExts();
    }
  }


  function isExtensionEnabled(extension, packs) {
    if (!packs || packs.length === 0) return false;
    for (let i = 0; i < packs.length; i++) {
      if (Config.curScheme.banPkg.hasOwnProperty(packs[i])) return false;
    }
    return true;
  }

  function toggleExtension(extension, packs) {
    if (loading) return;
    const ban = Config.curScheme.banPkg;
    const allEnabled = isExtensionEnabled(extension, packs);
    for (let i = 0; i < packs.length; i++) {
      const p = packs[i];
      if (allEnabled) {
        ban[p] = [];
      } else {
        delete ban[p];
      }
      Ltk.updatePackageEnable(p, !allEnabled);
    }
    Config.curSchemeChanged();
  }

  function toggleGeneralPack(pkgName, enabled) {
    if (loading) return;
    const ban = Config.curScheme.banPkg;
    if (enabled) {
      delete ban[pkgName];
    } else {
      ban[pkgName] = [];
    }
    Ltk.updatePackageEnable(pkgName, enabled);
    Config.curSchemeChanged();
  }

  function setAllGeneralPacks(enabled) {
    if (loading) return;
    const ban = Config.curScheme.banPkg;
    for (let i = 0; i < root.generalPackGroups.length; i++) {
      const packs = root.generalPackGroups[i].packs;
      for (let j = 0; j < packs.length; j++) {
        const p = packs[j];
        if (enabled) {
          delete ban[p];
        } else {
          ban[p] = [];
        }
        Ltk.updatePackageEnable(p, enabled);
      }
    }
    Config.curSchemeChanged();
  }

  function revertGeneralPacks() {
    if (loading) return;
    const ban = Config.curScheme.banPkg;
    for (let i = 0; i < root.generalPackGroups.length; i++) {
      const packs = root.generalPackGroups[i].packs;
      for (let j = 0; j < packs.length; j++) {
        const p = packs[j];
        const disabled = ban.hasOwnProperty(p);
        if (disabled) {
          delete ban[p];
        } else {
          ban[p] = [];
        }
        Ltk.updatePackageEnable(p, disabled);
      }
    }
    Config.curSchemeChanged();
  }

  function setAllCardPacks(enabled) {
    if (loading) return;
    const packs = Config.curScheme.banCardPkg;
    packs.length = 0;
    if (!enabled) {
      for (let i = 0; i < cpacklist.count; i++) {
        packs.push(cpacklist.get(i).orig_name);
      }
    }
    for (let i = 0; i < cpacklist.count; i++) {
      const orig = cpacklist.get(i).orig_name;
      Ltk.updatePackageEnable(orig, enabled);
      cpacklist.setProperty(i, "pkg_enabled", enabled);
    }
    Config.curSchemeChanged();
  }

  function revertCardPacks() {
    if (loading) return;
    const packs = Config.curScheme.banCardPkg;
    packs.length = 0;
    for (let i = 0; i < cpacklist.count; i++) {
      const item = cpacklist.get(i);
      const newEnabled = !item.pkg_enabled;
      if (!newEnabled) {
        packs.push(item.orig_name);
      }
      Ltk.updatePackageEnable(item.orig_name, newEnabled);
      cpacklist.setProperty(i, "pkg_enabled", newEnabled);
    }
    Config.curSchemeChanged();
  }

  function cloneObject(obj) {
    const ret = {};
    for (let k in obj) {
      ret[k] = obj[k];
    }
    return ret;
  }

  function toggleExpand(extension) {
    const map = root.expandedGroups;
    map[extension] = !map[extension];
    root.expandedGroups = cloneObject(map);
  }

  function refreshLocalPackages() {
    loading = true;
    cpacklist.clear();
    let orig;

    const c = Ltk.getAllCardPack();
    const allowedCard = [];
    for (orig of c) {
      if (Config.serverHiddenPacks.includes(orig)) continue;
      if (Config.serverPackSyncSupported) {
        const ext = Lua.fn(`function(pk) return Fk:getExtensionName(pk) end`)(orig);
        if (!PackSync.isExtensionAllowedOnServer(ext)) continue;
      }
      allowedCard.push(orig);
    }

    if (Config.curScheme.banCardPkg.length === 0) {
      let visibleCount = 0;
      for (orig of allowedCard) {
        if (visibleCount >= 2) {
          Config.curScheme.banCardPkg.push(orig);
          Ltk.updatePackageEnable(orig, false);
        } else {
          Ltk.updatePackageEnable(orig, true);
        }
        visibleCount++;
      }
      Config.curSchemeChanged();
    }

    for (orig of allowedCard) {
      cpacklist.append({
        name: Lua.tr(orig),
        orig_name: orig,
        pkg_enabled: !Config.curScheme.banCardPkg.includes(orig),
      });
    }

    const all = Ltk.getAllGeneralPack();
    const groups = {};
    for (let i = 0; i < all.length; i++) {
      const pkg = all[i];
      if (Config.serverHiddenPacks.includes(pkg)) continue;
      const ext = Ltk.getGeneralPackExtensionName(pkg);
      if (Config.serverPackSyncSupported && !PackSync.isExtensionAllowedOnServer(ext)) continue;
      if (!groups[ext]) groups[ext] = [];
      groups[ext].push(pkg);
    }
    const arr = [];
    for (let ext in groups) {
      arr.push({ extension: ext, packs: groups[ext] });
    }
    root.generalPackGroups = arr;
    loading = false;
  }

  Component.onCompleted: {
    refreshLocalPackages();
    refreshMissingExts();
  }
}
