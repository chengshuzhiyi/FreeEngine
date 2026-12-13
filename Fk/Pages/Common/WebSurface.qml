// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtWebView

WebView {
  signal finished(bool ok, string error)
  settings.allowFileAccess: false
  Component.onCompleted: {
    if (Qt.platform.os === "android") settings.localContentCanAccessFileUrls = false
  }
  onLoadingChanged: function(request) {
    if (request.status === WebView.LoadSucceededStatus)
      finished(true, "")
    else if (request.status === WebView.LoadFailedStatus)
      finished(false, request.errorString)
  }
}
