// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import Fk
import Fk.Widgets as W

Item {
  id: root
  anchors.fill: parent
  property var selectedServer: serverModel.get(serverList.currentIndex)
  property string editorServerKey: ""
  property bool refreshingServerList: false

  onSelectedServerChanged: if (!refreshingServerList) updateServerEditor();

  function finishInput() {
    Qt.inputMethod.commit();
    root.forceActiveFocus(Qt.OtherFocusReason);
    Qt.inputMethod.hide();
  }

  function updateServerEditor() {
    const server = selectedServer;
    const key = server ? JSON.stringify([server.addr, server.port]) : "";
    // Replacing a selected list row must not reset text or IME composition.
    if (key === editorServerKey) return;
    finishInput();
    editorServerKey = key;
    addressEdit.text = server?.addr ?? "";
    portEdit.text = server ? String(server.port) : "";
    usernameEdit.text = server?.username ?? "";
    passwordEdit.text = server?.password ?? "";
  }

  readonly property string serverListUrl:
    "https://cnb.cool/chenshuzhiyi/freekill-server-list/-/git/raw/master/server-list.json"

  Timer {
    id: opTimer
    interval: 5000
  }

  Component {
    id: serverDelegate

    Item {
      height: 64
      width: serverList.width / 2 - 4

      RowLayout {
        anchors.fill: parent
        spacing: 16

        Item {}

        Image {
          id: serverIcon
          Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
          Layout.preferredHeight: 56
          Layout.preferredWidth: 56
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          source: {
            if (!favicon) return SkinBank.miscDir + "server_icon";
            if (favicon === "default") return AppPath + "/image/icon.png";
            return favicon;
          }
          onStatusChanged: {
            if (status === Image.Error) {
              source = SkinBank.miscDir + "server_icon";
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
            text: {
              if (name) return name;
              let a = addr;
              let p = port;
              if (p === 9527) p = 0;
              if (a.includes(":") && p) { // IPv6
                a = `[${a}]`;
              }
              if (p) {
                p = `:${p}`;
              } else {
                p = "";
              }
              return `${a}${p}`;
            }
            font.bold: true
            color: favicon ? "black" : "gray"
          }

          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
            text: delay + " ms " + misMatchMsg
            textFormat: TextEdit.RichText
            color: {
              if (delay < 0) {
                return "gray";
              } else if (delay >= 0 && delay < 100) {
                return "green";
              } else if (delay >= 100 && delay < 500) {
                return "orange";
              } else {
                return "red";
              }
            }
          }
        }

        Text {
          text: online + "/<font size='1'>" + capacity + "</font>"
          font.pixelSize: 26
          color: favicon ? "black" : "gray"
        }

        Item {}
      }

      W.TapHandler {
        onTapped: {
          if (serverList.currentIndex === index) {
            serverList.currentIndex = -1;
          } else {
            serverList.currentIndex = index;
          }
        }
      }

      ToolButton {
        x: parent.width - 32
        y: parent.height / 2 - 8
        Layout.preferredWidth: 32
        Layout.preferredHeight: 32
        visible: !!favorite
        text: "⋮"
        onClicked: {
          if (menu.visible){
            menu.close();
          } else {
            menu.open();
          }
        }

        Menu {
          id: menu
          MenuItem {
            text: qsTr("Remove from Favorites")
            onTriggered: {
              removeFavorite(addr, port);
            }
          }
        }
      }

      ColumnLayout {
        x: 6
        height: parent.height
        Item { Layout.fillHeight: true }
        Image {
          Layout.preferredWidth: 24; Layout.preferredHeight: 23
          source: SkinBank.miscDir + "network_local"
          visible: lan
        }
        Image {
          Layout.preferredWidth: 24; Layout.preferredHeight: 23
          source: SkinBank.miscDir + "favorite"
          visible: favorite
        }
      }
    }
  }

  RowLayout {
    id: serverListBar
    height: childrenRect.height
    width: serverList.width
    Text {
      text: qsTr("List of Favorites and Public Servers")
      font.pixelSize: 18
      x: 32; y: 8
    }
    Item { Layout.fillWidth: true }
    Button {
      text: qsTr("Refresh List")
      enabled: !opTimer.running
      onClicked: {
        opTimer.start();
        fetchPublicServerList();
        for (let i = 0; i < serverModel.count; i++) {
          const item = serverModel.get(i);
          if (!item.favorite && !item.lan) break;
          item.delayBegin = (new Date).getTime();
          Backend.getServerInfo(item.addr, item.port);
        }
      }
    }

    Button {
      text: qsTr("Detect LAN")
      enabled: !opTimer.running
      onClicked: {
        opTimer.start();
        Backend.detectServer();
      }
    }

    Button {
      text: qsTr("Go Back")
      onClicked: {
        root.finishInput();
        serverDialog.hide();
      }
    }
  }

  ColumnLayout {
    id: serverPanel
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 8
    height: parent.height - 16
    width: parent.width * 0.3
    TextField {
      id: addressEdit
      objectName: "serverAddressInput"
      maximumLength: 64
      Layout.fillWidth: true
      placeholderText: qsTr("Server Address")
      EnterKey.type: Qt.EnterKeyDone
      onAccepted: root.finishInput()
    }
    TextField {
      id: portEdit
      objectName: "serverPortInput"
      maximumLength: 6
      Layout.fillWidth: true
      placeholderText: qsTr("Port")
      EnterKey.type: Qt.EnterKeyDone
      onAccepted: root.finishInput()
    }
    Flickable {
      Layout.fillHeight: true
      Layout.fillWidth: true
      contentHeight: descText.height
      clip: true
      Text {
        id: descText
        width: parent.width
        text: formatDescription(selectedServer?.description ?? "")
        textFormat: Text.RichText
        linkColor: "#0066CC"
        wrapMode: Text.WrapAnywhere
        font.pixelSize: 18
        onLinkActivated: link => App.openWeb(link)
      }
    }
    RowLayout {
      Layout.fillWidth: true
      TextField {
        id: usernameEdit
        objectName: "serverUsernameInput"
        maximumLength: 32
        Layout.fillWidth: true
        placeholderText: qsTr("Username")
        EnterKey.type: Qt.EnterKeyDone
        onAccepted: root.finishInput()
      }
      TextField {
        id: passwordEdit
        objectName: "serverPasswordInput"
        maximumLength: 32
        Layout.fillWidth: true
        placeholderText: qsTr("Password")
        passwordCharacter: "*"
        echoMode: TextInput.Password
        EnterKey.type: Qt.EnterKeyDone
        onAccepted: root.finishInput()
      }
    }
    Button {
      text: qsTr("LOGIN (Auto-registration)")
      Layout.fillWidth: true
      enabled: !!(addressEdit.text && portEdit.text &&
        usernameEdit.text && passwordEdit.text)
      onClicked: {
        root.finishInput();
        const _addr = addressEdit.text;
        const _port = parseInt(portEdit.text);
        const _username = usernameEdit.text;
        const _password = passwordEdit.text;
        Config.screenName = _username;
        Config.password = _password;
        App.setBusy(true);
        Config.serverAddr = _addr;
        Config.serverPort = _port;
        let name = selectedServer?.name;
        if (_addr !== selectedServer?.addr || _port !== selectedServer?.port) {
          name = "";
        }
        addFavorite(Config.serverAddr, Config.serverPort, name,
          Config.screenName, Config.password);

        Backend.joinServer(_addr, _port);
        ClientInstance.setLoginInfo(Config.screenName, Config.password);
      }
    }
    Button {
      text: qsTr("Remove from Favorites")
      Layout.fillWidth: true
      visible: false // !!(selectedServer?.favorite) // 暂时禁用
      onClicked: {
        removeFavorite(selectedServer.addr, selectedServer.port);
      }
    }
  }

  GridView {
    id: serverList
    height: parent.height - 16 - serverListBar.height
    width: parent.width - 24 - serverPanel.width
    anchors.top: serverListBar.bottom
    anchors.left: parent.left
    anchors.margins: 8
    model: ListModel { id: serverModel }
    delegate: serverDelegate
    cellHeight: 64 + 8
    cellWidth: serverList.width / 2
    clip: true
    highlight: Rectangle {
      color: "#AA9ABFEF"; radius: 5
      // border.color: "black"; border.width: 2
    }
    currentIndex: -1
  }

  // 服务器描述既可能是纯文本，也可能自带 HTML
  function formatDescription(desc) {
    if (!desc) return "";
    const s = String(desc);
    if (/<\/?[a-zA-Z][^>]*>/.test(s)) {
      // 已是富文本：规整标签内的空格与引号，Qt 富文本只渲染有限标签且不执行脚本
      return s.replace(/<[^>]*>/g, tag => tag
        .replace(/\s*=\s*/g, "=")
        .replace(/'([^']*)'/g, '"$1"'));
    }
    return linkifyDescription(s).replace(/\n/g, "<br>");
  }

  // 纯文本描述：转义后再把裸 http(s) 链接转成可点击的锚点
  function linkifyDescription(desc) {
    if (!desc) return "";
    const esc = s => s.replace(/&/g, "&amp;")
      .replace(/</g, "&lt;").replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;").replace(/'/g, "&#39;");
    let out = "";
    let last = 0;
    const re = /https?:\/\/[^\s<>"']+/g;
    let m;
    while ((m = re.exec(desc)) !== null) {
      let url = m[0];
      let tail = "";
      while (/[.,;:!?)\]}"'。，；：！？、）】》”’]$/.test(url)) {
        tail = url.slice(-1) + tail;
        url = url.slice(0, -1);
      }
      out += esc(desc.slice(last, m.index));
      out += '<a href="' + esc(url) + '">' + esc(url) + "</a>" + esc(tail);
      last = m.index + m[0].length;
    }
    out += esc(desc.slice(last));
    return out;
  }

  function addFavorite(addr, port, name, username, password) {
    Config.addFavorite(addr, port, name, username, password);
    for (let i = 0; i < serverModel.count; i++) {
      const s = serverModel.get(i);
      if (s.addr === addr && s.port === port) {
        s.name = name;
        s.username = username;
        s.password = password;
        s.favorite = true;
        if (i !== 0) serverModel.move(i, 0, 1);
        return;
      }
    }
    serverModel.insert(0, {
      addr, port, name, username, password,
      misMatchMsg: "",
      description: qsTr("Server not up"),
      online: "?",
      capacity: "??",
      favicon: "",
      delayBegin: (new Date).getTime(),
      delay: -1,
      favorite: true,
      lan: false,
    });
    Backend.getServerInfo(addr, port);
  }

  function removeFavorite(addr, port) {
    Config.removeFavorite(addr, port);
    for (let i = 0; i < serverModel.count; i++) {
      const s = serverModel.get(i);
      if (s.addr === addr && s.port === port && s.favorite) {
        serverModel.remove(i);
        serverList.currentIndex = -1;
        return;
      }
    }
  }

  function addLANServer(addr) {
    const port = 9527;
    if (Config.findFavorite(addr, port)) return;
    for (let i = 0; i < serverModel.count; i++) {
      const s = serverModel.get(i);
      if (s.addr === addr && s.port === port && s.lan) {
        s.delayBegin = (new Date).getTime();
        Backend.getServerInfo(addr, port);
        return;
      }
      if (!s.lan && !s.favorite) break;
    }
    serverModel.insert(0, {
      addr, port,
      name: "",
      username: "",
      password: "",
      misMatchMsg: "",
      description: qsTr("Server not up"),
      online: "?",
      capacity: "??",
      favicon: "",
      delayBegin: (new Date).getTime(),
      delay: -1,
      favorite: false,
      lan: true,
    });
    Backend.getServerInfo(addr, port);
  }

  function updateServerDetail(addr, port, data) {
    const [ver, icon, desc, capacity, count] = data;
    for (let i = 0; i < serverModel.count; i++) {
      const item = serverModel.get(i);
      const ip = item.addr;
      const itemPort = item.port;
      if (addr === ip && port == itemPort) {
        const ms = (new Date).getTime();
        item.misMatchMsg = "";
        if (ver.endsWith("+")) {
          const [x, y, z] = FkVersion.split('.').map(Number);
          const requiredVersionClean = ver.slice(0, -1);
          const [x2, y2, z2] = requiredVersionClean.split('.').map(Number);

          // 离散数学这一块
          let ok = ((x > x2) || (x == x2 && y > y2) || (x == x2 && y == y2 && z >= z2));

          if (ok) {
            item.misMatchMsg = qsTr("@VersionMatch").arg(ver);
          } else {
            item.misMatchMsg = qsTr("@VersionMismatch").arg(ver);
          }
        } else if (FkVersion !== ver) {
          item.misMatchMsg = qsTr("@VersionMismatch").arg(ver);
        }

        item.delay = ms - item.delayBegin;
        item.description = desc;
        item.favicon = icon;
        item.online = count.toString();
        item.capacity = capacity.toString();
        return;
      }
    }
  }

  function appendServers(list) {
    if (!(list instanceof Array)) return;
    for (const server of list) {
      const addr = server.addr ?? "";
      const port = server.port ?? 0;
      if (!addr || port <= 0) continue; 
      let exists = false;
      for (let i = 0; i < serverModel.count; i++) {
        const s = serverModel.get(i);
        if (s.addr === addr && s.port === port) {
          exists = true;
          break;
        }
      }
      if (exists) continue;
      serverModel.append({
        addr, port,
        name: server.name ?? "",
        username: server.username ?? "",
        password: server.password ?? "",
        misMatchMsg: "",
        description: qsTr("Server not up"),
        online: "?",
        capacity: "??",
        favicon: "",
        delayBegin: (new Date).getTime(),
        delay: -1,
        favorite: !!server.password,
        lan: false,
      });
      Backend.getServerInfo(addr, port);
    }
  }

  // 兼容旧列表数据，删除重复服务器
  function dedupeServers() {
    const seen = new Set();
    for (let i = serverModel.count - 1; i >= 0; i--) {
      const s = serverModel.get(i);
      const key = s.addr + "/" + s.port;
      if (seen.has(key)) {
        serverModel.remove(i);
      } else {
        seen.add(key);
      }
    }
  }

  function applyPublicServerList(list) {
    let selAddr, selPort;
    if (serverList.currentIndex >= 0) {
      const sel = serverModel.get(serverList.currentIndex);
      if (sel) { selAddr = sel.addr; selPort = sel.port; }
    }
    refreshingServerList = true;
    try {
      for (let i = serverModel.count - 1; i >= 0; i--) {
        const s = serverModel.get(i);
        if (!s.favorite && !s.lan) serverModel.remove(i);
      }
      appendServers(list);
      dedupeServers();
      if (selAddr !== undefined) {
        serverList.currentIndex = -1;
        for (let i = 0; i < serverModel.count; i++) {
          const s = serverModel.get(i);
          if (s.addr === selAddr && s.port === selPort) {
            serverList.currentIndex = i;
            break;
          }
        }
      }
    } finally {
      refreshingServerList = false;
      updateServerEditor();
    }
  }

  function readCache(key) {
    const c = Config.conf?.serverListCache;
    return (c && c[key] !== undefined) ? c[key] : null;
  }

  function writeCache(key, value) {
    if (!Config.conf) return;
    if (!Config.conf.serverListCache) Config.conf.serverListCache = {};
    Config.conf.serverListCache[key] = value;
  }

  function fetchPublicServerList() {
    const etag = readCache("etag");
    const xhr = new XMLHttpRequest();
    xhr.open("GET", serverListUrl);
    if (etag) xhr.setRequestHeader("If-None-Match", etag);
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return;
      const status = xhr.status;
      const cachedJson = readCache("json");
      if (status !== 200 || cachedJson === xhr.responseText) { // 调用则先添加一次
        if (cachedJson) {
          try { applyPublicServerList(JSON.parse(cachedJson)); } catch (e) {}
        }
        return;
      }
      let list;
      try {
        list = JSON.parse(xhr.responseText);
      } catch (e) {
        return;
      }
      if (!(list instanceof Array)) return;
      applyPublicServerList(list);
      writeCache("json", xhr.responseText);
      let newEtag = "";
      try {
        const headers = xhr.getAllResponseHeaders();
        for (const line of headers.split("\n")) {
          const idx = line.indexOf(":");
          if (idx < 0) continue;
          const name = line.slice(0, idx).trim().toLowerCase();
          if (name === "etag") {
            newEtag = line.slice(idx + 1).trim();
            break;
          }
        }
      } catch (e) {}
      if (newEtag) writeCache("etag", newEtag);
      Config.saveConf();
    };
    xhr.send();
  }

  function loadConfig() {
    if (serverModel.count === 0) {
      appendServers(Config.favoriteServers);
      let list = null;
      const cachedJson = readCache("json");
      if (cachedJson) {
        try { list = JSON.parse(cachedJson); } catch (e) {}
      }
      if (!(list instanceof Array)) {
        try {
          list = JSON.parse(Backend.getPublicServerList());
        } catch (e) {
          list = [];
        }
        if (!(list instanceof Array)) list = [];
      }
      appendServers(list);
    }
    dedupeServers();
    fetchPublicServerList();
  }
}
