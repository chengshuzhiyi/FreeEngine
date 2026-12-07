// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Fk

// 管理版本：优先读取 CI 发布的 update.json，失败时回退解析 Releases 页面。
// 是否可更新按 release 附件时间判断；下载后做大小/哈希校验，再尝试安装。
Popup {
  id: root
  parent: Overlay.overlay

  readonly property string manifestUrl:
    "https://cnb.cool/chenshuzhiyi/fox/FreeEngine/-/git/raw/update-manifest/update.json"
  readonly property string releasesPageUrl:
    "https://cnb.cool/chenshuzhiyi/fox/FreeEngine/-/releases"
  readonly property string downloadBase: "https://cnb.cool"

  // update.json 缓存 10 分钟，避免每次打开面板都请求
  readonly property int cacheTtl: 10 * 60 * 1000
  property string cacheJson: ""
  property double cacheAt: 0

  property bool loading: false
  property bool downloading: false
  property bool installing: false
  property real progress: 0
  property bool hasUpdate: false
  // 当前系统适用附件中最新版本的 tag，供启动页提示使用
  property string latestTag: ""
  // 是否由启动页静默检查触发（不打开面板）
  property bool silentCheck: false
  property string statusText: ""
  property string fallbackUrl: ""
  property bool statusError: false
  property string pendingUrl: ""

  readonly property string installKind:
    (typeof Backend !== "undefined") ? Backend.installKind() : "unknown"
  readonly property bool canInstall:
    installKind === "android" || installKind === "portable"

  // 静默检查结束（启动页据此提示有新版本）
  signal checked(bool hasUpdate, string latestTag)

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

  function tagOf(rel) {
    const t = rel.tag_name || rel.tag_ref || "";
    return String(t).split("/").pop();
  }

  function isDraft(rel) {
    return rel.draft === true || rel.is_draft === true;
  }

  function assetSize(a) {
    if (a.size !== undefined && a.size !== null) return a.size;
    return a.size_in_byte || 0;
  }

  function assetUrlOf(a) {
    if (a.browser_download_url) return a.browser_download_url;
    return downloadBase + (a.path || "");
  }

  function assetTimeMs(a) {
    const t = a.updated_at || a.uploaded_at || a.created_at || "";
    const ms = Date.parse(t);
    return isNaN(ms) ? 0 : ms;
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

  function applyReleases(rels) {
    releaseModel.clear();
    loading = false;

    const cur = currentTag();
    let count = 0;
    let newest = 0;
    let newestTag = "";
    let curTime = 0;

    for (let i = 0; i < rels.length; i++) {
      const rel = rels[i];
      if (!rel || isDraft(rel)) continue;
      const asset = pickAsset(rel);
      if (!asset) continue;

      const tag = tagOf(rel);
      const t = assetTimeMs(asset);
      if (t > newest) {
        newest = t;
        newestTag = tag;
      }
      if (tag === cur) curTime = t;

      const bytes = assetSize(asset);
      const date = String(asset.updated_at || asset.uploaded_at
                          || asset.created_at || rel.published_at || "").slice(0, 10);

      releaseModel.append({
        tag: tag,
        date: date,
        size: bytes ? (bytes / 1048576).toFixed(1) + " MB" : "",
        isLatest: !!rel.is_latest,
        isCurrent: tag === cur,
        url: assetUrlOf(asset),
        name: asset.name || "update",
        hashAlgo: asset.hash_algo || "",
        hashValue: asset.hash_value || "",
        sizeBytes: bytes
      });
      count++;
    }

    // 附件时间比当前版本更新 -> 可更新；当前版本不在列表里时退回本地安装时间
    const localTime = (typeof Backend !== "undefined") ? Backend.installTime() : 0;
    hasUpdate = newest > 0
      && (curTime > 0 ? newest > curTime : newest > localTime);
    latestTag = newestTag;
    statusError = count === 0;
    statusText = count > 0 ? "" : qsTr("没有找到适用于当前系统的安装包");
    // 本平台一个包都没匹配到时不发信号，留给页面兜底解析；
    // 兜底仍失败则该次静默检查无提示，下次启动再试。
    if (silentCheck && count > 0) {
      silentCheck = false;
      checked(hasUpdate, latestTag);
    }
    return count;
  }

  // 静默检查：不打开面板，完成后发 checked 信号供启动页提示
  function checkSilently() {
    if (loading) return;
    silentCheck = true;
    load(false);
  }

  function load(force) {
    if (!force && loading) return;
    if (!force && cacheJson !== "" && (Date.now() - cacheAt) < cacheTtl) {
      try {
        const d = JSON.parse(cacheJson);
        if (d.releases instanceof Array) {
          applyReleases(d.releases);
          return;
        }
      } catch (e) {}
    }

    releaseModel.clear();
    loading = true;
    statusError = false;
    statusText = qsTr("正在获取版本列表…");
    fallbackUrl = "";
    hasUpdate = false;
    fetchManifest();
  }

  // 1) 优先读 CI 发布的静态清单
  function fetchManifest() {
    const xhr = new XMLHttpRequest();
    xhr.open("GET", manifestUrl);
    xhr.timeout = 15000;
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return;
      if (xhr.status === 200) {
        try {
          const d = JSON.parse(xhr.responseText);
          if (d && d.releases instanceof Array && d.releases.length > 0) {
            // 清单里没有当前平台的包时（例如刚发布、清单尚未刷新）回退解析页面
            if (applyReleases(d.releases) > 0) {
              cacheJson = xhr.responseText;
              cacheAt = Date.now();
              return;
            }
          }
        } catch (e) {}
      }
      fetchPage();
    };
    xhr.ontimeout = function() { fetchPage(); };
    xhr.send();
  }

  // 2) 兜底：解析 Releases 页面里的 __NEXT_DATA__
  function fetchPage() {
    loading = true;
    const xhr = new XMLHttpRequest();
    xhr.open("GET", releasesPageUrl);
    xhr.timeout = 15000;
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return;
      loading = false;

      if (xhr.status !== 200) {
        statusError = true;
        statusText = qsTr("无法连接版本服务器（HTTP %1）").arg(xhr.status);
        return;
      }

      const m = xhr.responseText.match(
        /<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/);
      if (!m) {
        statusError = true;
        statusText = qsTr("无法解析版本信息");
        return;
      }

      let d;
      try {
        d = JSON.parse(m[1]);
      } catch (e) {
        statusError = true;
        statusText = qsTr("无法解析版本信息");
        return;
      }

      let rels = null;
      try {
        const st = d.props.pageProps.initialState.slug.repo;
        if (st.index && st.index.releasesInfo && st.index.releasesInfo.releases)
          rels = st.index.releasesInfo.releases;
        else if (st.releases && st.releases.list && st.releases.list.data)
          rels = st.releases.list.data.releases;
      } catch (e) {}

      if (!(rels instanceof Array)) {
        statusError = true;
        statusText = qsTr("无法解析版本信息");
        return;
      }

      cacheJson = JSON.stringify({ schema: 1, releases: rels });
      cacheAt = Date.now();
      applyReleases(rels);
    };
    xhr.ontimeout = function() {
      loading = false;
      statusError = true;
      statusText = qsTr("连接版本服务器超时");
    };
    xhr.send();
  }

  function installFrom(path) {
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
      fallbackUrl = pendingUrl;
      Qt.openUrlExternally(pendingUrl);
    }
  }

  function startUpdate(tag, url, name, algo, hash, bytes) {
    if (downloading || installing) return;
    const size = bytes > 0 ? bytes : -1;

    // 旧客户端没有这两个接口：直接退回「总是下载」，避免调用未定义方法报错
    const canVerify = typeof Backend.verifyUpdateFile === "function"
      && typeof Backend.updateFilePath === "function";

    // 本地已有同哈希的安装包时直接安装；缺失或远端文件已变化才重新下载
    if (canVerify && Backend.verifyUpdateFile(name, algo || "", hash || "", size)) {
      installFrom(Backend.updateFilePath(name));
      return;
    }

    downloading = true;
    installing = false;
    progress = 0;
    fallbackUrl = "";
    statusError = false;
    statusText = qsTr("正在下载 %1…").arg(tag);
    Backend.downloadUpdate(url, name, algo || "", hash || "",
                           bytes > 0 ? bytes : -1);
  }

  function onDownloadFinished(ok, path, err) {
    if (!downloading) return;

    if (!ok) {
      downloading = false;
      statusError = true;
      statusText = qsTr("下载失败：%1").arg(err);
      return;
    }

    installFrom(path);
  }

  onAboutToShow: {
    // 用户主动打开面板，取消静默提示状态
    silentCheck = false;
    load(false);
  }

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
                textFormat: Text.PlainText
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
              textFormat: Text.PlainText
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
              root.startUpdate(model.tag, model.url, model.name,
                               model.hashAlgo, model.hashValue, model.sizeBytes);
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
        onClicked: root.load(true)
      }

      Button {
        text: qsTr("关闭")
        enabled: !root.downloading && !root.installing
        onClicked: root.close()
      }
    }
  }
}
