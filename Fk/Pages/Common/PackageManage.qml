// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk
import Fk.Components.Common
import Fk.Widgets as W

W.PageBase {
  id: root

  property var fullPackageList: []
  property int marvelSelectedCount: 0

  readonly property var marvelPacks: [
    { display: "漫威群英传", url: "https://cnb.cool/chenshuzhiyi/dr-marvel" },
    { display: "红骷髅的崛起", url: "https://cnb.cool/chenshuzhiyi/dr-marvel-the_rise_of_redskull" },
    { display: "银河头号通缉犯", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-the_galaxys_most_wanted" },
    { display: "疯狂泰坦之影", url: "https://cnb.cool/chenshuzhiyi/dr-marvel-the_mad_titans_shadow" },
    { display: "邪恶图谋", url: "https://cnb.cool/chenshuzhiyi/dr-marvel-sinister_motives" },
    { display: "变种人纪元", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-mutant_genesis" },
    { display: "次世代进化", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-next_evolution" },
    { display: "天启时代", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-age_of_apocalypse" },
    { display: "神盾局特工", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-agents_of_SHIELD" },
    { display: "内战", url: "https://cnb.cool/chenshuzhiyi/dr-marvel-civilwar" },
    { display: "无惧邪祟", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-fear_no_evil" },
    { display: "英雄补充包1~5循环", url: "https://cnb.cool/chenshuzhiyi/dr-marvel-herodlc" },
    { display: "英雄补充包6~11循环", url: "https://cnb.cool/DRkamu.rmq/dr-marvel-herodlc2" },
    { display: "剧本补充包", url: "https://cnb.cool/chenshuzhiyi/dr-marvel-scenario" }
  ]

  ToolBar {
    id: bar
    width: parent.width
    RowLayout {
      anchors.fill: parent
      ToolButton {
        icon.source: AppPath + "/image/modmaker/back"
        onClicked: App.quitPage();
      }
      Label {
        text: qsTr("Package Manager")
        horizontalAlignment: Qt.AlignHCenter
        Layout.fillWidth: true
      }
      TextField {
        id: searchField
        placeholderText: qsTr("Search package...")
        Layout.preferredWidth: 220
        clip: true
        onTextChanged: filterPackageList()
      }
      ToolButton {
        icon.source: AppPath + "/image/modmaker/menu"
        onClicked: menu.open()

        Menu {
          id: menu
          y: bar.height

          MenuItem {
            text: qsTr("Enable All")
            onTriggered: {
              // 先同步 fullPackageList（作为搜索/过滤的数据源）
              for (let i = 0; i < fullPackageList.length; i++)
                fullPackageList[i].enabled = "1";
              // 再逐条更新 packageModel（保留 contentY 不跳回顶部）
              for (let i = 0; i < packageModel.count; i++) {
                const name = packageModel.get(i).pkgName;
                Pacman.enablePack(name);
                packageModel.setProperty(i, "pkgEnabled", "1");
              }
            }
          }
          MenuItem {
            text: qsTr("Disable All")
            onTriggered: {
              for (let i = 0; i < fullPackageList.length; i++)
                fullPackageList[i].enabled = "0";
              for (let i = 0; i < packageModel.count; i++) {
                const name = packageModel.get(i).pkgName;
                Pacman.disablePack(name);
                packageModel.setProperty(i, "pkgEnabled", "0");
              }
            }
          }
          MenuItem {
            text: qsTr("Upgrade All")
            onTriggered: {
              // 逐包调用已有的 upgradePackByName（它内部只改单条，保留 contentY）
              for (let i = 0; i < packageModel.count; i++) {
                upgradePackByName(packageModel.get(i).pkgName);
              }
            }
          }
          MenuSeparator {}
          MenuItem {
            text: qsTr("Install Marvel Packs")
            onTriggered: Qt.callLater(() => marvelPackDialog.open())
          }
          MenuItem {
            visible: Config.serverPackSyncSupported
            height: visible ? implicitHeight : 0
            text: {
              const t = qsTr("Download Server Packs");
              return (t && t !== "Download Server Packs") ? t : PackSync.tr("Download Server Packs");
            }
            onTriggered: {
              refreshServerPackList();
              serverPackDialog.open();
            }
          }
        }
      }
    }
  }

  Rectangle {
    width: parent.width
    height: parent.height - bar.height - urlInstaller.height
    anchors.top: bar.bottom
    color: "snow"
    opacity: 0.75
    clip: true

    ListView {
      id: packageList
      clip: true
      anchors.fill: parent
      model: ListModel {
        id: packageModel
      }
      delegate: ItemDelegate {
        width: root.width
        height: 64

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 8
          Text {
            text: "<b>" + pkgName + "</b> (" + pkgVersion + ")"
            font.pixelSize: 18
            textFormat: Text.RichText
            color: pkgEnabled === "1" ? "black" : "grey"
          }
          Text {
            text: pkgURL
            color: pkgEnabled === "1" ? "black" : "grey"
          }
        }

        Button {
          id: enableBtn
          text: pkgEnabled === "0" ? qsTr("Enable") : qsTr("Disable")
          anchors.right: upgradeBtn.left
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          onClicked: {
            if (pkgEnabled === "0") {
              Pacman.enablePack(pkgName);
              syncPackStatus(pkgName, "1");
            } else {
              Pacman.disablePack(pkgName);
              syncPackStatus(pkgName, "0");
            }
          }
        }

        Button {
          id: upgradeBtn
          text: qsTr("Upgrade")
          anchors.right: delBtn.left
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          onClicked: {
            upgradePackByName(pkgName);
          }
        }

        Button {
          id: delBtn
          text: qsTr("Remove")
          anchors.right: parent.right
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          onClicked: {
            Pacman.removePack(pkgName);
            removeFromFullList(pkgName);
          }
        }

        onClicked: {
          Backend.copyToClipboard(pkgURL);
          App.showToast(qsTr("Copied %1.").arg(pkgURL));
        }
      }
    }
  }

  Rectangle {
    id: urlInstaller
    width: parent.width
    height: childrenRect.height
    color: "snow"
    opacity: 0.75
    anchors.bottom: parent.bottom

    RowLayout {
      width: parent.width
      TextField {
        id: urlEdit
        Layout.fillWidth: true
        clip: true
      }

      Button {
        text: qsTr("Install From URL")
        enabled: parseUrls(urlEdit.text).length > 0
        onClicked: {
          const urls = parseUrls(urlEdit.text);
          if (urls.length === 0) return;
          const summary = urls.map(u => ({ name: nameFromUrl(u), url: u, hash: "" }));
          urlEdit.text = "";
          App.enterNewPage(Qt.createComponent("Fk.Pages.Common", "PackageDownload"), { pendingSummary: summary });
        }
      }
    }
  }

  // 按空格、逗号、分号、换行符分隔链接并去重
  function parseUrls(text) {
    return text.split(/[\s,;]+/).map(s => s.trim()).filter(s => s.length > 0);
  }

  function nameFromUrl(url) {
    let u = url;
    while (u.length > 0 && u.charAt(u.length - 1) === "/") {
      u = u.substring(0, u.length - 1);
    }
    let last = u.substring(u.lastIndexOf("/") + 1);
    if (last.length > 4 && last.substring(last.length - 4) === ".git") {
      last = last.substring(0, last.length - 4);
    }
    return last;
  }

  function updatePackageList() {
    packageModel.clear();
    const data = JSON.parse(Pacman.listPackages());
    fullPackageList = data;
    filterPackageList();
  }

  function filterPackageList() {
    packageModel.clear();
    const keyword = searchField.text.trim().toLowerCase();
    const list = keyword === "" ? fullPackageList : fullPackageList.filter(e => {
      return e.name.toLowerCase().includes(keyword);
    });
    list.forEach(e => packageModel.append({
      pkgName: e.name,
      pkgURL: e.url,
      pkgVersion: e.hash.substring(0, 8),
      pkgEnabled: e.enabled
    }));
  }

  // 同步单个包的启用状态：
  //   ① 改 fullPackageList 中的 enabled（作为数据源，后续 filter/search 要用）
  //   ② 在 packageModel 中按 pkgName 找对应行，setProperty 单独改一行的 pkgEnabled
  //   → 不再 clear()+append() 重建整个 ListModel，避免 ListView.contentY 归零跳回顶部
  function syncPackStatus(name, enabled) {
    // step1: fullPackageList 同步
    for (let i = 0; i < fullPackageList.length; i++) {
      if (fullPackageList[i].name === name) {
        fullPackageList[i].enabled = enabled;
        break;
      }
    }
    // step2: packageModel 局部更新（只改当前显示在列表里的这一行）
    for (let i = 0; i < packageModel.count; i++) {
      if (packageModel.get(i).pkgName === name) {
        packageModel.setProperty(i, "pkgEnabled", enabled);
        break;
      }
    }
  }

  // 从 fullPackageList 移除 + packageModel.remove 单条删除
  function removeFromFullList(name) {
    // step1: fullPackageList 移除
    for (let i = 0; i < fullPackageList.length; i++) {
      if (fullPackageList[i].name === name) {
        fullPackageList.splice(i, 1);
        break;
      }
    }
    // step2: packageModel.remove 删除当前显示的这一行，其余 delegate 不销毁
    // contentY 不会被重置为 0
    for (let i = 0; i < packageModel.count; i++) {
      if (packageModel.get(i).pkgName === name) {
        packageModel.remove(i);
        break;
      }
    }
  }

  // 升级单个包：单条局部更新，不重建整个模型
  function upgradePackByName(name) {
    Pacman.upgradePack(name);
    const data = JSON.parse(Pacman.listPackages());
    const e = data.find(d => d.name === name);
    if (!e) return;

    // step1: fullPackageList 更新对应条目
    for (let i = 0; i < fullPackageList.length; i++) {
      if (fullPackageList[i].name === name) {
        fullPackageList[i] = e;
        break;
      }
    }

    // step2: packageModel 局部改 pkgVersion / pkgEnabled
    const newVersion = (e.hash && typeof e.hash === "string") ? e.hash.substring(0, 8) : (e.hash || "");
    for (let i = 0; i < packageModel.count; i++) {
      if (packageModel.get(i).pkgName === name) {
        packageModel.setProperty(i, "pkgVersion", newVersion);
        packageModel.setProperty(i, "pkgEnabled", e.enabled);
        break;
      }
    }
  }

  function downloadComplete() {
    const idx = packageList.currentIndex;
    updatePackageList();
    packageList.currentIndex = idx;
    App.setBusy(false);
  }

  function showTransferProgress(sender, data) {
    let msg = '';
    if (data.received_objects == data.total_objects) {
      msg = ("Resolving deltas %1/%2")
                     .arg(data.indexed_deltas)
                     .arg(data.total_deltas);
    } else if (data.total_objects > 0) {
      msg = ("Received %1/%2 objects (%3) in %4 KiB")
                     .arg(data.received_objects)
                     .arg(data.total_objects)
                     .arg(data.indexed_objects)
                     .arg(data.received_bytes / 1024);
    }
    console.log(msg);
  }

  ListModel {
    id: marvelModel
    Component.onCompleted: {
      for (let p of root.marvelPacks)
        append({ packName: p.display, url: p.url, selected: false, installed: false });
    }
  }

  // 重算可勾选的包数，并同步“全选”状态
  function refreshMarvelCount() {
    let n = 0, total = 0;
    for (let i = 0; i < marvelModel.count; i++) {
      const m = marvelModel.get(i);
      if (m.installed)
        continue;
      total++;
      if (m.selected)
        n++;
    }
    marvelSelectedCount = n;
    selectAllCb.enabled = total > 0;
    selectAllCb.checked = total > 0 && n === total;
  }

  Popup {
    id: marvelPackDialog
    parent: Overlay.overlay
    width: Math.min(parent ? parent.width * 0.9 : 400, 400)
    height: Math.min(parent ? parent.height * 0.9 : 480, 480)
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? (parent.height - height) / 2 : 0
    modal: true
    padding: 8
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    // 打开时刷新已安装状态，已安装的包置灰不可选
    onAboutToShow: {
      const installed = JSON.parse(Pacman.listPackages()).map(e => e.name);
      for (let i = 0; i < marvelModel.count; i++) {
        marvelModel.setProperty(i, "selected", false);
        marvelModel.setProperty(i, "installed",
          installed.indexOf(root.nameFromUrl(marvelModel.get(i).url)) !== -1);
      }
      refreshMarvelCount();
    }

    background: Rectangle {
      color: "#FAFAFB"
      radius: 5
      border.color: "#E7E7E8"
      border.width: 1
    }

    contentItem: ColumnLayout {
      width: marvelPackDialog.availableWidth
      height: marvelPackDialog.availableHeight
      spacing: 4

      RowLayout {
        Layout.fillWidth: true
        Label {
          text: qsTr("Select packs to install") + " (" + marvelModel.count + ")"
          font.pixelSize: 14
          font.bold: true
          Layout.fillWidth: true
        }
        CheckBox {
          id: selectAllCb
          text: qsTr("All")
          font.pixelSize: 13
          onClicked: {
            for (let i = 0; i < marvelModel.count; i++)
              if (!marvelModel.get(i).installed)
                marvelModel.setProperty(i, "selected", selectAllCb.checked);
            refreshMarvelCount();
          }
        }
      }

      ListView {
        id: marvelList
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 0
        model: marvelModel

        // 滚动条
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AlwaysOn
        }

        delegate: CheckBox {
          id: packCb
          width: parent.width
          height: 30
          verticalPadding: 5
          text: model.packName + (model.installed ? " (" + qsTr("Installed") + ")" : "")
          enabled: !model.installed
          font.pixelSize: 13
          onToggled: {
            marvelModel.setProperty(index, "selected", checked);
            refreshMarvelCount();
          }
          Binding { target: packCb; property: "checked"; value: model.selected }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        Button {
          text: qsTr("Cancel")
          font.pixelSize: 13
          onClicked: marvelPackDialog.close()
        }
        Button {
          text: qsTr("Install")
          font.pixelSize: 13
          enabled: root.marvelSelectedCount > 0
          onClicked: {
            const packs = [];
            for (let i = 0; i < marvelModel.count; i++) {
              const m = marvelModel.get(i);
              if (m.selected)
                packs.push({ name: root.nameFromUrl(m.url), url: m.url, hash: "" });
            }
            const base = root.marvelPacks[0];
            const baseName = root.nameFromUrl(base.url);
            if (packs.length && !packs.some(p => p.name === baseName))
              packs.unshift({ name: baseName, url: base.url, hash: "" });
            marvelPackDialog.close();
            if (packs.length)
              App.enterNewPage(Qt.createComponent("Fk.Pages.Common", "PackageDownload"), { pendingSummary: packs });
          }
        }
      }
    }
  }

  ListModel {
    id: serverPackModel
  }

  // 用服务器下发的扩展包目录填充列表；已安装且启用且 hash 一致的不再显示
  function refreshServerPackList() {
    serverPackModel.clear();
    if (!Config.serverPackSyncSupported) return;
    const map = PackSync.installedMap();
    const missing = PackSync.missingServerPacks();
    for (let p of missing) {
      const st = PackSync.packStatus(p, map);
      serverPackModel.append({
        packName: p.name,
        displayTitle: PackSync.localizedLabel(p),
        summaryText: PackSync.formatContentSummary(p, false),
        statusText: PackSync.statusLabel(st),
        url: p.url || "",
        hash: p.hash || "",
        selected: true,
        outdated: st === "outdated",
      });
    }
  }

  Popup {
    id: serverPackDialog
    parent: Overlay.overlay
    modal: true
    anchors.centerIn: parent
    padding: 0
    clip: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    readonly property real uiScale: Config.winScale > 0 ? Config.winScale : 1
    readonly property real logicalW: Math.min(580, Math.max(420, (Config.winWidth / uiScale) * 0.86))
    readonly property real logicalH: Math.min(460, Math.max(300, (Config.winHeight / uiScale) * 0.84))
    width: logicalW * uiScale
    height: logicalH * uiScale

    background: Rectangle {
      color: "#FAFAFB"
      radius: 10 * serverPackDialog.uiScale
      border.color: "#D4D4DC"
      border.width: Math.max(1, serverPackDialog.uiScale)
    }

    Item {
      anchors.centerIn: parent
      width: parent.width / serverPackDialog.uiScale
      height: parent.height / serverPackDialog.uiScale
      scale: serverPackDialog.uiScale
      clip: true

      ColumnLayout {
          anchors.fill: parent
          anchors.margins: 14
          spacing: 8

          Label {
            Layout.fillWidth: true
            text: {
              const t = qsTr("Server packs available for download");
              const title = (t && t !== "Server packs available for download")
                ? t : PackSync.tr("Server packs available for download");
              return title + " (" + serverPackModel.count + ")";
            }
            font.pixelSize: 15
            font.bold: true
            color: "#1D1D1F"
            wrapMode: Text.WordWrap
          }

          ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 90
            clip: true
            spacing: 6
            model: serverPackModel

            ScrollBar.vertical: W.CommonScrollBar {}

            delegate: Rectangle {
              width: ListView.view.width - 10
              implicitHeight: rowCol.implicitHeight + 12
              radius: 7
              color: "#FFFFFF"
              border.color: "#E4E4E8"
              border.width: 1

              ColumnLayout {
                id: rowCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 8
                spacing: 3

                CheckBox {
                  id: serverPackCb
                  Layout.fillWidth: true
                  padding: 0
                  verticalPadding: 2
                  text: model.displayTitle
                    + (model.displayTitle !== model.packName ? " (" + model.packName + ")" : "")
                    + " [" + model.statusText + "]"
                  font.pixelSize: 13
                  onToggled: serverPackModel.setProperty(index, "selected", checked)
                  Binding { target: serverPackCb; property: "checked"; value: model.selected }
                }

                Text {
                  visible: (model.summaryText || "") !== ""
                  Layout.fillWidth: true
                  Layout.leftMargin: 28
                  text: model.summaryText || ""
                  font.pixelSize: 11
                  color: "#52525B"
                  wrapMode: Text.WordWrap
                }
              }
            }
          }

          Label {
            Layout.fillWidth: true
            visible: serverPackModel.count === 0
            text: {
              const t = qsTr("No server pack to download. Please connect to a server first.");
              return (t && t !== "No server pack to download. Please connect to a server first.")
                ? t : PackSync.tr("No server pack to download. Please connect to a server first.");
            }
            wrapMode: Text.WordWrap
            font.pixelSize: 13
            color: "#52525B"
          }

          RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 10
            Item { Layout.fillWidth: true }
            PackActionButton {
              text: {
                const t = qsTr("Cancel");
                return (t && t !== "Cancel") ? t : PackSync.tr("PackSyncCancel");
              }
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: serverPackDialog.close()
            }
            PackActionButton {
              primary: true
              accentColor: "#E81A62"
              text: {
                const t = qsTr("Download");
                return (t && t !== "Download") ? t : PackSync.tr("PackSyncDownload");
              }
              enabled: serverPackModel.count > 0
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: implicitWidth
              Layout.preferredHeight: implicitHeight
              onClicked: {
                const selected = [];
                for (let i = 0; i < serverPackModel.count; i++) {
                  const m = serverPackModel.get(i);
                  if (m.selected)
                    selected.push({ name: m.packName, url: m.url, hash: m.hash });
                }
                const packs = PackSync.expandWithDeps(selected).map(p => ({
                  name: p.name, url: p.url || "", hash: p.hash || ""
                }));
                serverPackDialog.close();
                if (packs.length)
                  App.enterNewPage(Qt.createComponent("Fk.Pages.Common", "PackageDownload"),
                                   { pendingSummary: packs, syncMode: true, disableUnlisted: false, fromLoginSync: false });
              }
            }
          }
        }
      }
    }

  Component.onCompleted: {
    updatePackageList();
  
    addCallback(Command.DownloadComplete, downloadComplete);
    addCallback(Command.PackageTransferProgress, showTransferProgress);
    addCallback("RefreshPackageList", updatePackageList);
  }
}
