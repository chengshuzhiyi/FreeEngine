import QtQuick

import Fk
import Fk.Widgets as W

W.PageBase {
  id: root


  property bool needRestart: false
  property bool coreChanged: false
  property var hasHandlerModel: []

  property var pendingSummary: null
  property var urlDownloadList: []
  property int urlDownloadIndex: 0
  // true 时表示按服务器清单同步（克隆/更新/启用），而不是只按 URL 安装新包
  property bool syncMode: false
  // true 时表示同步清单外的包会被禁用（全量同步）；false 表示仅选择性同步本次清单
  property bool disableUnlisted: false
  // true 时表示来自登录握手前的自动包同步（尚未启动客户端 Lua VM，仅 core 变动需重启）
  property bool fromLoginSync: false

  function packChangedText() {
    const tr = qsTr("PackChanged");
    if (tr && tr !== "PackChanged") return tr;
    return PackSync.tr("PackChangedFallback");
  }

  function setPackages(summary) {
    const normalized = PackSync.normalizeData(summary);
    const list = Array.isArray(normalized) ? normalized : [];
    const all = Config.installedPacks();
    packageModel.clear();
    hasHandlerModel = [];
    currentPackageIndex = 0;

    let willChange = false;
    for (let rawItem of list) {
      const data = Object.assign({}, rawItem);
      data.name = data.name || "";
      data.url = data.url || "";
      data.hash = data.hash || "";
      const local = all.find(d => d.name === data.name);
      data.oldHash = (local && local.hash) ? local.hash : "(nil)";
      data.oldEnabled = !!local && (local.enabled === "1" || local.enabled === 1 || local.enabled === true);
      if (!local || (data.hash !== "" && local.hash !== data.hash) || !data.oldEnabled)
        willChange = true;
      packageModel.append(data);
    }

    // 登录前同步尚未加载任何业务 Lua VM，只需在 freekill-core 变动时重启（100% 兼容历史流程）；
    // 进入大厅后的全屏同步如果修改了已加载包，则提示重启生效。
    if (syncMode && !fromLoginSync && willChange)
      root.needRestart = true;
  }

  property int currentPackageIndex: 0

  function scrollToFirstError() {
    for (let i = 0; i < packageRepeater.count; i++) {
      const it = packageRepeater.itemAt(i);
      if (it && it.hasError) {
        root.currentPackageIndex = i;
        packagePage.contentY = i * it.height;
        return true;
      }
    }
    return false;
  }

  function downloadComplete(sender, data) {
    const item = packageRepeater.itemAt(root.currentPackageIndex);
    if (item && !item.hasError) {
      item.subTitle = "<font color='lime'>✓</font> Download Complete.";
    }

    let coreItem, coreModel;
    for (let i = 0; i < packageRepeater.count; i++) {
      const it = packageRepeater.itemAt(i);
      if (it && it.myName === "freekill-core") {
        coreItem = it;
        coreModel = packageModel.get(i);
        break;
      }
    }
    if (coreItem && coreModel) {
      if (coreModel.oldHash !== coreModel.hash && coreItem.hasError === false) {
        root.coreChanged = true;
        root.needRestart = true;
      }
    }

    // 每下载完一个包就通知刷新列表
    Mediator.notify(root, "RefreshPackageList", "");

    if (urlDownloadList.length > 0) {
      if (urlDownloadIndex < urlDownloadList.length) {
        downloadNextUrl();
        return;
      }
      finishUrlDownload();
      return;
    }

    scrollToFirstError();
    if (hasHandlerModel.length > 0) {
      repairButton.visible = true;
    }
    backButton.visible = true;
  }

  function downloadNextUrl() {
    if (urlDownloadIndex >= urlDownloadList.length) return;
    const entry = urlDownloadList[urlDownloadIndex];

    let item = null;
    for (let i = 0; i < packageRepeater.count; i++) {
      const it = packageRepeater.itemAt(i);
      if (it.myName === entry.name) {
        item = it;
        root.currentPackageIndex = i;
        packagePage.contentY = i * it.height;
        break;
      }
    }
    urlDownloadIndex++;

    if (entry.oldHash && entry.oldHash !== "(nil)") {
      if (item) {
        item.subTitle = "扩展包已存在，跳过。";
      }
      Mediator.notify(root, "RefreshPackageList", "");
      if (urlDownloadIndex < urlDownloadList.length) {
        downloadNextUrl();
      } else {
        finishUrlDownload();
      }
      return;
    }

    Pacman.downloadNewPack(entry.url, true);
  }

  function finishUrlDownload() {
    scrollToFirstError();
    if (hasHandlerModel.length > 0) {
      repairButton.visible = true;
    }
    backButton.visible = true;
  }

  function setDownloadingPackage(sender, name) {
    for (let i = 0; i < packageRepeater.count; i++) {
      const item = packageRepeater.itemAt(i);
      if (item && item.myName === name) {
        const oldItem = packageRepeater.itemAt(root.currentPackageIndex);
        if (i !== root.currentPackageIndex && oldItem && !oldItem.hasError) {
          oldItem.subTitle = "<font color='lime'>✓</font> Download Complete.";
        }

        root.currentPackageIndex = i;
        packagePage.contentY = i * item.height;
        return;
      }
    }
  }

  function setDownloadError(sender, msg) {
    const item = packageRepeater.itemAt(root.currentPackageIndex);
    if (item) {
      item.hasError = true;
      item.subTitle = "<font color='red'>✗</font> " + msg;
      if (item.myName !== "freekill-core") {
        [item.errorMsg, item.errorHandler] = fastRepair(msg);
        if (item.errorHandler !== null) {
          root.hasHandlerModel.push(root.currentPackageIndex);
        }
      }
    }

    // 通过链接下载出错后继续处理下一个包
    if (urlDownloadList.length > 0) {
      Mediator.notify(root, "RefreshPackageList", "");
      if (urlDownloadIndex < urlDownloadList.length) {
        downloadNextUrl();
      } else {
        finishUrlDownload();
      }
    }
  }

  function showTransferProgress(sender, data) {
    const item = packageRepeater.itemAt(root.currentPackageIndex);
    if (!item) return;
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
    item.subTitle = "<font color='blue'>↓</font> " + msg;
  }

  W.PreferencePage {
    id: packagePage
    height: parent.height * 0.9
    width: parent.width * 0.5
    groupWidth: width * 0.9
    x: parent.width * 0.1
    y: parent.height * 0.05
    clip: true

    Behavior on contentY {
      NumberAnimation { duration: 100 }
    }

    W.PreferenceGroup {
      Repeater {
        id: packageRepeater
        model: ListModel { id: packageModel }

        W.ActionRow {
          property string myName: name
          property bool hasError: false
          property string errorMsg: ""
          property var errorHandler: null

          title: {
            const old = oldHash === "(nil)" ? oldHash : String(oldHash || "").substring(0, 8);
            const now = String(hash || "").substring(0, 8);
            let ret = `<b>${name}</b> `;
            if (old === now) {
              ret += "（无变化）"; //(Nothing to do)
            } else {
              ret += `${old} -> ${now}`;
            }
            if (errorMsg !== "") {
              ret += qsTr("Download Error: %1").arg(qsTr(errorMsg));
            }
            return ret;
          }
          subTitle: "⏰ Please wait..."

          Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: "#E91E63"
            border.width: 4
            visible: root.currentPackageIndex === index
          }

          W.ButtonContent {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Fix")
            visible: parent.errorHandler !== null
            onClicked: {;
              parent.errorHandler(parent.myName, index);
              root.hasHandlerModel.remove(index);
            }
          }
        }
      }
    }
  }

  Rectangle {
    anchors.left: packagePage.right
    anchors.leftMargin: 8
    width: parent.width * 0.3
    height: parent.height * 0.9
    y: parent.height * 0.05
    radius: 16
    color: "#80FFFFFF"
    border.color: "#eeeeee"

    Text {
      anchors.top: parent.top
      anchors.topMargin: 8
      width: parent.width - 16
      x: 8
      font.pixelSize: 20
      wrapMode: Text.WrapAnywhere

      text: qsTr("DownloadMsg") + (root.needRestart ? (root.coreChanged ? qsTr("CoreChanged") : root.packChangedText()) : "")
    }

    W.ButtonContent {
      id: backButton
      visible: false
      text: root.needRestart ? qsTr("Done. Click to exit.") : qsTr("Done. Click to return.")
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 8
      width: parent.width - 16
      x: 8

      onClicked: {
        if (root.needRestart) {
          Config.saveConf();
          Qt.quit();
        } else {
          App.quitPage();
        }
      }
    }

    W.ButtonContent {
      id: repairButton
      visible: false
      text: qsTr("Fix All and Exit")
      anchors.bottom: backButton.top
      anchors.bottomMargin: 8
      width: parent.width - 16
      x: 8

      onClicked: {
        for (let idx of root.hasHandlerModel) {
          const it = packageRepeater.itemAt(idx);
          it.errorHandler(it.myName, idx);
        }
        App.quitPage();
      }
    }
  }

  Component.onCompleted: {
    PackSync.blockingPageActive = true;
    addCallback(Command.DownloadComplete, downloadComplete);
    addCallback(Command.SetDownloadingPackage, setDownloadingPackage);
    addCallback(Command.PackageDownloadError, setDownloadError);
    addCallback(Command.PackageTransferProgress, showTransferProgress);

    if (pendingSummary) {
      setPackages(pendingSummary);
      if (packageModel.count === 0) {
        backButton.visible = true;
        return;
      }
      if (syncMode) {
        // 交给 C++ 统一处理克隆、检出到指定 hash、启用
        if (!disableUnlisted && Pacman.supportsSelectiveSync === true)
          Pacman.loadSummary(JSON.stringify(pendingSummary), true, false);
        else
          Pacman.loadSummary(JSON.stringify(pendingSummary), true);
      } else {
        urlDownloadList = pendingSummary.slice();
        urlDownloadIndex = 0;
        downloadNextUrl();
      }
    }
  }

  Component.onDestruction: {
    PackSync.blockingPageActive = false;
  }

  function fastRepair(errorMsg) {
    if (/Workspace is dirty/g.exec(errorMsg)) {
      return ["Workspace has unsaved changes", (packageName, index) => {
        console.log("Uninstalling " + packageName);
        Pacman.removePack(packageName);
        // updatePackageList();
        packageModel.remove(index);
      }];
    }else if (/exists and is not an empty directory/g.exec(errorMsg)) {
      return ["Directory exists and is not empty", null];
    } else if (/o such file or directory/g.exec(errorMsg)) {
      return ["No such file or directory", (packageName, index) => {
        console.log("Uninstalling " + packageName);
        Pacman.removePack(packageName);
        // updatePackageList();
        packageModel.remove(index);
      }];
    } else if (/authentiation required but no callback is set/g.exec(errorMsg)) {
      return ["Repository URL is inaccessible", null];
    } else if (/no match for id/g.exec(errorMsg)) {
      return ["Requested version not found", null];
    } else if (/Http/g.exec(errorMsg)) {
      return ["Network error", null];
    }
  
    return [null, null];
  }
}
