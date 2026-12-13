// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Dialogs
import Fk
import "Files" as Files

Window {
    id: window
    visible: true
    width: 980; height: 680
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    opacity: 0.005
    property var page
    property bool picked: false
    property string received: ""
    property string failure: ""
    QtObject {
        id: mock
        signal accepted()
        signal fileImportFinished(int id, string fileUrl, string error)
        property url selectedFile: "file:///C:/test%23.jpg"
    }
    Files.Picker {
        id: androidPicker
        nativeDialog: mock
        purpose: "replay"
        bridge: mock
        onChosen: (file) => window.received = file.toString()
        onFailed: (message) => window.failure = message
    }
    function checkImport() {
        received = ""
        androidPicker.pending = 7
        mock.fileImportFinished(6, "file:///ignored", "")
        if (received || androidPicker.pending !== 7) return false
        mock.fileImportFinished(7, "", "")
        if (received || failure || androidPicker.pending) return false
        androidPicker.pending = 8
        mock.fileImportFinished(8, "", "denied")
        if (received || failure !== "denied" || androidPicker.pending) return false
        androidPicker.pending = 9
        mock.fileImportFinished(9, "file:///ok.fk.rep", "")
        return received === "file:///ok.fk.rep" && !androidPicker.pending
    }
    Files.Picker {
        id: test
        nativeDialog: mock
        purpose: "roomBg"
        onChosen: (file) => window.picked = file.toString() === mock.selectedFile.toString()
    }
    Connections {
        target: Mediator
        function onCommandGot(sender, command, data) {
            if (command !== Command.PushPage) return
            window.page = data.component.createObject(window.contentItem, data.prop)
            window.page.anchors.fill = window.contentItem
        }
    }
    Component.onCompleted: {
        mock.accepted()
        if (!picked || !checkImport() || App.webAddress("file:///a") || App.webAddress("javascript:alert(1)")
            || App.webAddress("https://user@example.org") || !App.webAddress("example.org")) {
            console.error("picker or URL validation failed")
            Qt.quit()
            return
        }
        for (const name of ["Pages/Common/Init", "Pages/Common/About", "Pages/Lobby/BGSetting",
                            "Pages/Lobby/Lobby", "Pages/Replay/ReplayRecordingFile", "Tools/SkinDebugger/Main"]) {
            const c = Qt.createComponent(Qt.resolvedUrl(name + ".qml"))
            if (c.status !== Component.Ready) {
                console.error(name, c.errorString())
                Qt.quit()
                return
            }
        }
        App.openWeb(Qt.application.arguments[1])
    }
    Timer {
        repeat: true; running: true; interval: 100
        onTriggered: {
            if (window.page && window.page.browser && window.page.browser.title === "Test") {
                console.log("FK_WEB_OK")
                window.page.destroy()
                stop()
                Qt.callLater(Qt.quit)
            }
        }
    }
    Timer { running: true; interval: 10000; onTriggered: Qt.quit() }
}
