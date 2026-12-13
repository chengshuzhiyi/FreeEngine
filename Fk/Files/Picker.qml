// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

// Also usable by the standalone skin debugger and by older desktop clients.
QtObject {
  id: picker
  required property var nativeDialog
  required property string purpose
  signal chosen(url file)
  signal failed(string message)
  property int pending: 0
  property var bridge: typeof Backend === "undefined" ? null : Backend

  function open() {
    if (pending) return
    if (Qt.platform.os !== "android" || !bridge || typeof bridge.requestFileImport !== "function") {
      nativeDialog.open()
      return
    }
    pending = bridge.requestFileImport(purpose)
    if (!pending) failed(qsTr("无法打开文件选择器，请返回游戏后重试。"))
  }

  property Connections local: Connections {
    target: picker.nativeDialog
    function onAccepted() {
      picker.chosen(picker.purpose === "skin" ? picker.nativeDialog.selectedFolder : picker.nativeDialog.selectedFile)
    }
  }
  property Connections android: Connections {
    target: picker.bridge
    ignoreUnknownSignals: true
    function onFileImportFinished(id, fileUrl, error) {
      if (!picker.pending || id !== picker.pending) return
      picker.pending = 0
      if (error) picker.failed(error)
      else if (fileUrl) picker.chosen(fileUrl)
    }
  }
}
