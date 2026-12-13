// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtWebSockets
import QtWebView

Window {
    id: window
    visible: true
    width: 800; height: 540
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    opacity: 0.005
    property bool webOk: false
    property bool socketOk: false
    function check() {
        if (socketOk && webOk) {
            console.log("FK_WEB_OK")
            Qt.quit()
        }
    }

    WebView {
        anchors.fill: parent
        settings.allowFileAccess: false
        url: Qt.application.arguments[1]
        onLoadingChanged: function(request) {
            console.log("web", request.url, request.status, request.errorString, title)
            if (request.status === WebView.LoadSucceededStatus) {
                runJavaScript("document.body.textContent.trim()", function(answer) {
                    console.log("page", answer)
                    window.webOk = String(answer).replace(/"/g, "") === "fk-42"
                    window.check()
                })
            }
        }
    }
    WebSocketServer {
        id: server
        host: "127.0.0.1"
        port: 0
        listen: true
        onClientConnected: function(socket) {
            socket.textMessageReceived.connect(function(text) { socket.sendTextMessage(text + "!") })
        }
    }
    WebSocket {
        id: client
        url: server.url
        active: server.port > 0
        onStatusChanged: if (client.status === WebSocket.Open) sendTextMessage("fk")
        onTextMessageReceived: function(text) {
            console.log("echo", text)
            window.socketOk = text === "fk!"
            window.check()
        }
    }
    Timer { running: true; interval: 18000; onTriggered: Qt.quit() }
}
