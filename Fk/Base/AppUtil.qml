pragma Singleton
import QtQuick
import Fk

// 一些Qml代码可能常用到的封装函数 省得写一堆notify

QtObject {
  function webAddress(value) {
    let url = String(value || "").trim()
    if (!url || /[\\\s\x00-\x1f]/.test(url)) return ""
    if (!/^https?:\/\//i.test(url)) {
      if (/^[a-z][a-z0-9+.-]*:/i.test(url) && !/^[a-z0-9.-]+:\d+(?:[\/?#]|$)/i.test(url))
        return ""
      url = "https://" + url
    }
    const parts = /^https?:\/\/(\[[a-f0-9:.]+\]|[^\/?#@:]+)(?::(\d{1,5}))?(?:[\/?#].*)?$/i.exec(url)
    if (!parts || Number(parts[2]) > 65535) return ""
    return url
  }

  function openWeb(link = "") {
    const url = webAddress(link)
    if (link && !url) {
      showToast(qsTr("仅支持 HTTP 和 HTTPS 网页。"))
      return
    }
    const component = Qt.createComponent("Fk.Pages.Common", "WebPage")
    if (component.status === Component.Ready)
      enterNewPage(component, { initialUrl: url })
    else if (url) Qt.openUrlExternally(url)
    else showToast(qsTr("未找到网页组件。"))
  }

  function enterNewPage(component, prop) {
    Mediator.notify(null, Command.PushPage, {
      component,
      prop,
    });
  }

  function changeRoomPage(data) {
    let c;
    if (!(data instanceof Object)) {
      c = Qt.createComponent("LunarLtk.Pages", "Room");
    } else {
      c = Lua.createComponent(data);
    }

    Mediator.notify(null, Command.ChangeRoomPage, c);
  }

  function quitPage() {
    Mediator.notify(null, Command.PopPage, null);
  }

  // 弹回主界面：清空栈内除 Init 外的所有页面（Lobby / 房间等）。
  // 用于退出大厅 / 断线重连等场景，避免栈内残留多个 Lobby 导致退回旧页面。
  // 登录成功进入大厅只清理页面，传 true 保留刚收到的账号会话数据。
  function backToStart(preserveSession = false) {
    Mediator.notify(null, Command.BackToStart, { preserveSession: preserveSession === true });
  }

  function showToast(s: string) {
    Mediator.notify(null, Command.ShowToast, s);
  }

  function setBusy(v: bool) {
    Mediator.notify(null, Command.SetBusyUI, v);
  }
}
