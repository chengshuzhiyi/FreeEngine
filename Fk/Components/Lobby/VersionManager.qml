// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk

// 管理版本：从 CNB Releases 拉取版本列表，按当前系统筛选安装包。
// 判断是否可更新：比较 release 附件的上传时间与当前版本对应附件的时间。
Popup {
  id: root
  parent: Overlay.overlay

  readonly property string releasesPageUrl:
    "https://cnb.cool/chenshuzhiyi/fox/FreeEngine/-/releases"
  readonly property string downloadBase: "https://cnb.cool"

  property bool loading: false
  property bool downloading: false
  property bool installing: false
  property real progress: 0
  property bool hasUpdate: false
  property string statusText: ""
  property string fallbackUrl: ""
  property bool statusError: false

  readonly property string installKind:
    (typeof Backend !== "undefined") ? Backend.installKind() : "unknown"
  readonly property bool canInstall:
    installKind === "android" || installKind === "portable"

  width: Math.min(parent ? parent.width * 0.9 : 560, 560)
  height: Math.min(parent ? parent.height * 0.85 : 600, 600)
  x: parent ? (parent.width - width) / 2 : 0
  y: parent ? (parent.height - height) / 2 : 0
  modal: true
  padding: 12
  closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

  ListModel { id: releaseModel }

  function currentTag() {
    return "v" + Cpp.version;
  }

  function isArm() {
    const a = (Cpp.arch || "").toLowerCase();
    return a.indexOf("arm") >= 0 || a.indexOf("aarch64") >= 0;
  }

  // 按当前系统/安装方式/架构挑选对应的安装包
  function pickAsset(rel) {
    const assets = rel.assets || [];
    const arm = isArm();
    const kind = root.installKind;

    function find(pred) {
      for (let i = 0; i < assets.length; i++) {
        const name = (assets[i].name || "").toLowerCase();
        if (pred(name)) return assets[i];
      }
      return null;
    }

    if (Cpp.os === "Android") return find(n => n.endsWith(".apk"));
    if (Cpp.os === "Win")
      return find(n => n.endsWith(".zip")) || find(n => n.endsWith(".7z"));
    if (Cpp.os === "Linux") {
      if (kind === "pacman") {
        const a = arm ? "aarch64" : "x86_64";
        return find(n => n.indexOf(a + ".pkg.tar.") >= 0);
      }
      if (kind === "dpkg")
        return find(n => n.endsWith(arm ? "-arm64.deb" : "-amd64.deb"));
      return find(n => n.endsWith(arm ? "linux-aarch64.tar.gz"
                                      : "linux-x86_64.tar.gz"));
    }
    return null;
  }

  function assetTime(asset) {
    if (!asset) return 0;
    const t = asset.uploaded_at || asset.created_at || "";
    const ms = Date.parse(t);
    return isNaN(ms) ? 0 : ms;
  }

  function releasesFromData(d) {
    try {
      const st = d.props.pageProps.initialState.slug.repo;
      if (st.index && st.index.releasesInfo && st.index.releasesInfo.releases)
        return st.index.releasesInfo.releases;
      if (st.releases && st.releases.list && st.releases.list.data
          && st.releases.list.data.releases)
        return st.releases.list.data.releases;
    } catch (e) {}
    return [];
  }

  function load() {
    releaseModel.clear();
    statusText = qsTr("正在获取版本列表…");
    statusError = false;
    fallbackUrl = "";
    loading = true;
    hasUpdate = false;

    const xhr = new XMLHttpRequest();
    xhr.open("GET", releasesPageUrl);
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return;
      loading = false;

      if (xhr.status !== 200) {
        statusText = qsTr("无法连接版本服务器（HTTP %1）").arg(xhr.status);
        return;
      }

      const m = xhr.responseText.match(
        /<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/);
      if (!m) {
        statusText = qsTr("无法解析版本信息");
        return;
      }

      let data;
      try {
        data = JSON.parse(m[1]);
      } catch (e) {
        statusText = qsTr("无法解析版本信息");
        return;
      }

      const rels = releasesFromData(data);
      const cur = currentTag();
      let count = 0;
      let newestTime = 0;
      let currentTime = 0;

      for (let i = 0; i < rels.length; i++) {
        const rel = rels[i];
        if (rel.is_draft) continue;
        const asset = pickAsset(rel);
        if (!asset) continue;

        const tag = String(rel.tag_ref || "").split("/").pop();
        const time = assetTime(asset);
        if (time > newestTime) newestTime = time;
        if (tag === cur) currentTime = time;

        const date = String(asset.uploaded_at || asset.created_at || "").slice(0, 10);
        const size = asset.size_in_byte
          ? (asset.size_in_byte / 1048576).toFixed(1) + " MB" : "";

        releaseModel.append({
          tag: tag,
          date: date,
          size: size,
          isLatest: !!rel.is_latest,
          isCurrent: tag === cur,
          url: downloadBase + (asset.path || ""),
          name: asset.name || "update"
        });
        count++;
      }

      // 附件时间比当前版本更新 -> 可更新；当前版本不在列表里时退回本地安装时间
      const localTime = (typeof Backend !== "undefined")
        ? Backend.installTime() : 0;
      hasUpdate = newestTime > 0
        && (currentTime > 0 ? newestTime > currentTime : newestTime > localTime);
      statusText = count > 0 ? "" : qsTr("没有找到适用于当前系统的安装包");
    };
    xhr.send();
  }

  function startUpdate(tag, url, name) {
    if (downloading || installing) return;
    downloading = true;
    installing = false;
    progress = 0;
    fallbackUrl = "";
    statusError = false;
    statusText = qsTr("正在下载 %1…").arg(tag);
    Backend.downloadUpdate(url, name);
  }

  function onDownloadFinished(ok, path, err) {
    if (!downloading) return;

    if (!ok) {
      downloading = false;
      statusError = true;
      statusText = qsTr("下载失败：%1").arg(err);
      return;
    }

    statusText = qsTr("正在安装…");
    installing = true;
    const started = Backend.installUpdate(path);
    downloading = false;

    if (started) {
      if (Cpp.os === "Android") {
        installing = false;
        statusText = qsTr("已调起安装器，请按系统提示完成安装。");
      } else {
        // 桌面端：更新脚本会等待本进程退出后覆盖文件并重启
        Qt.quit();
      }
    } else {
      installing = false;
      statusError = true;
      statusText = qsTr("当前系统无法自动安装，已为你打开下载地址。");
      root.fallbackUrl = root.pendingUrl;
      Qt.openUrlExternally(root.pendingUrl);
    }
  }

  // 记录本次下载对应的地址，安装失败时用于回退
  property string pendingUrl: ""

  onAboutToShow: load()

  Connections {
    target: typeof Backend !== "undefined" ? Backend : null

    function onUpdateDownloadProgress(received, total) {
      if (!root.downloading) return;
      root.progress = total > 0 ? received / total : 0;
      const pct = Math.floor(root.progress * 100);
      root.statusText = qsTr("正在下载… %1%").arg(pct);
    }

    function onUpdateDownloadFinished(ok, path, err) {
      root.onDownloadFinished(ok, path, err);
    }
  }

  background: Rectangle {
    color: "#FAFAFB"
    radius: 6
    border.color: "#E7E7E8"
    border.width: 1
  }

  contentItem: ColumnLayout {
    width: root.availableWidth
    height: root.availableHeight
    spacing: 8

    Label {
      Layout.fillWidth: true
      text: qsTr("管理版本")
      font.pixelSize: 18
      font.bold: true
    }

    Label {
      Layout.fillWidth: true
      text: qsTr("当前版本：") + Cpp.version + "（" + Cpp.os + " / " + Cpp.arch + "）"
      font.pixelSize: 13
      color: root.hasUpdate ? "#1E8E3E" : "#666666"
      textFormat: Text.PlainText
    }

    Label {
      Layout.fillWidth: true
      visible: root.canInstall
      text: Cpp.os === "Android"
        ? qsTr("下载完成后会调起系统安装器；首次需允许「安装未知应用」。")
        : qsTr("下载完成后会自动替换文件并重启程序，扩展包与配置会保留。")
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: "#888888"
    }

    Label {
      Layout.fillWidth: true
      visible: !root.canInstall
      text: Cpp.os === "Linux"
        ? qsTr("当前为系统包安装，请使用包管理器更新（apt / pacman 等），不支持应用内覆盖安装。")
        : qsTr("当前安装方式不支持应用内更新，请从 Releases 页面下载完整安装包覆盖安装。")
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: "#C0392B"
    }

    ProgressBar {
      Layout.fillWidth: true
      visible: root.downloading || root.installing
      from: 0
      to: 1
      value: root.progress
      indeterminate: root.installing
    }

    Label {
      Layout.fillWidth: true
      visible: root.statusText !== ""
      text: root.statusText
      wrapMode: Text.WordWrap
      font.pixelSize: 13
      color: root.statusError ? "#C0392B" : "#666666"
    }

    ListView {
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      model: releaseModel
      spacing: 6

      delegate: Rectangle {
        width: ListView.view.width
        height: 64
        radius: 4
        color: "#FFFFFF"
        border.color: "#E7E7E8"
        border.width: 1

        RowLayout {
          anchors.fill: parent
          anchors.margins: 8
          spacing: 8

          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
              spacing: 6

              Label {
                text: model.tag
                font.pixelSize: 15
                font.bold: true
              }
              Label {
                visible: model.isLatest
                text: qsTr("最新")
                font.pixelSize: 11
                color: "#1E8E3E"
              }
              Label {
                visible: model.isCurrent
                text: qsTr("当前")
                font.pixelSize: 11
                color: "#1A73E8"
              }
              Label {
                visible: model.isCurrent && root.hasUpdate
                text: qsTr("有新附件")
                font.pixelSize: 11
                color: "#E37400"
              }
            }

            Label {
              text: model.date + (model.size ? "  ·  " + model.size : "")
              font.pixelSize: 12
              color: "#888888"
            }
          }

          Button {
            enabled: root.canInstall && !root.downloading && !root.installing
              && (!model.isCurrent || root.hasUpdate)
            text: !root.canInstall
              ? qsTr("请用包管理器更新")
              : ((model.isCurrent && !root.hasUpdate)
                  ? qsTr("已是最新")
                  : (model.isCurrent ? qsTr("重新安装") : qsTr("下载并安装")))
            onClicked: {
              root.pendingUrl = model.url;
              root.startUpdate(model.tag, model.url, model.name);
            }
          }
        }
      }
    }

    RowLayout {
      Layout.fillWidth: true

      Button {
        text: qsTr("在浏览器中查看全部版本")
        flat: true
        onClicked: Qt.openUrlExternally(root.releasesPageUrl)
      }

      Item { Layout.fillWidth: true }

      Button {
        visible: root.fallbackUrl !== ""
        text: qsTr("用浏览器下载")
        onClicked: Qt.openUrlExternally(root.fallbackUrl)
      }

      Button {
        text: qsTr("刷新")
        enabled: !root.loading && !root.downloading && !root.installing
        onClicked: root.load()
      }

      Button {
        text: qsTr("关闭")
        enabled: !root.downloading && !root.installing
        onClicked: root.close()
      }
    }
  }
}
