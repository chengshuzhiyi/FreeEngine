// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Fk
import Fk.Widgets as W

W.PageBase {
  id: page
  property string initialUrl: ""
  property string destination: ""
  property string message: ""
  property bool busy: false
  readonly property var browser: surface.item
  readonly property bool embedded: Qt.platform.os === "windows" || Qt.platform.os === "android"

  function navigate(input) {
    const url = App.webAddress(input)
    if (!url) {
      message = qsTr("请输入有效的 HTTP 或 HTTPS 网址。")
      return
    }
    address.text = url
    address.focus = false
    Qt.inputMethod.hide()
    destination = url
    message = ""
    busy = true
    watchdog.restart()
    if (!embedded || surface.status === Loader.Error) {
      unavailable()
    } else if (browser) {
      if (browser.url.toString() === url) browser.reload()
      else browser.url = url
    } else {
      surface.source = Qt.resolvedUrl("WebSurface.qml")
    }
  }
  function unavailable() {
    busy = false
    watchdog.stop()
    message = qsTr("内置网页不可用，可点“外部打开”使用系统浏览器。")
  }
  Component.onCompleted: {
    if (initialUrl) navigate(initialUrl)
    else address.forceActiveFocus()
  }
  Timer { id: watchdog; interval: 20000; onTriggered: page.unavailable() }
  Connections {
    target: page.browser
    ignoreUnknownSignals: true
    function onUrlChanged() {
      if (page.browser && !address.activeFocus && page.browser.url.toString())
        address.text = page.browser.url.toString()
    }
    function onFinished(ok, error) {
      watchdog.stop()
      page.busy = false
      page.message = ok ? "" : qsTr("加载失败，可重试或在外部打开。") + " " + error
    }
  }

  Rectangle { anchors.fill: parent; color: "#f5f7fa" }
  ColumnLayout {
    anchors.fill: parent
    spacing: 0
    RowLayout {
      Layout.fillWidth: true
      Layout.margins: 8
      spacing: 6
      Button {
        text: qsTr("返回")
        enabled: !!page.browser && page.browser.canGoBack
        onClicked: page.browser.goBack()
      }
      Button {
        text: qsTr("前进")
        enabled: !!page.browser && page.browser.canGoForward
        onClicked: page.browser.goForward()
      }
      TextField {
        id: address
        objectName: "webAddress"
        Layout.fillWidth: true
        placeholderText: qsTr("输入网址，例如 https://example.org")
        inputMethodHints: Qt.ImhUrlCharactersOnly
        selectByMouse: true
        onAccepted: page.navigate(text)
      }
      Button {
        text: page.browser && address.text === page.browser.url.toString() ? qsTr("刷新") : qsTr("访问")
        onClicked: page.navigate(address.text)
      }
      Button {
        text: qsTr("外部打开")
        enabled: !!App.webAddress(address.text)
        onClicked: if (!Qt.openUrlExternally(App.webAddress(address.text))) page.unavailable()
      }
      Button { text: qsTr("关闭"); onClicked: App.quitPage() }
    }
    Label {
      Layout.fillWidth: true
      Layout.leftMargin: 12
      Layout.rightMargin: 12
      Layout.bottomMargin: 5
      color: page.message ? "#a33621" : "#3f536c"
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: page.message || (page.busy ? qsTr("正在连接…") : page.browser ? page.browser.title : qsTr("网页"))
    }
    // Native views cannot be covered by Qt Quick controls.
    Loader {
      id: surface
      Layout.fillWidth: true
      Layout.fillHeight: true
      onLoaded: item.url = page.destination
      onStatusChanged: if (status === Loader.Error) page.unavailable()
    }
  }
}
