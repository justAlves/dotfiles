import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

PanelWindow {
    id: bar
    visible: true
    exclusiveZone: 34
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "dynamic-island"
    anchors { top: true }
    implicitWidth: islandWidth
    implicitHeight: root.controlCenterVisible ? (root.controlCenterPage === "home" ? 104 : (root.controlCenterPage === "audio" ? 330 : 250)) : 80
    color: "transparent"

    property string mediaText: ""
    property string mediaClass: "stopped"
    property real mediaPosition: 0
    property real mediaLength: 0
    property var cavaValues: [0.12, 0.12, 0.12, 0.12, 0.12, 0.12, 0.12, 0.12]
    property real wavePulse: 0
    property string timeText: Qt.formatDateTime(new Date(), "HH:mm")
    property int activeWorkspace: 1
    property bool mediaPreview: false
    property bool mediaOpen: mediaPreview || islandHover.hovered
    property string notificationApp: ""
    property string notificationSummary: ""
    property string notificationBody: ""
    property var activeNotification: null
    property int controlVolume: 0
    property int pendingControlVolume: 0
    property bool adjustingVolume: false
    property bool controlMuted: false
    property var audioSinks: []
    property int islandWidth: mode === "clock" ? 160 : (mode === "media" ? (mediaOpen ? 430 : 190) : (mode === "control" ? 430 : 520))
    property string mode: root.controlCenterVisible ? "control" : (notificationSummary !== "" ? "notification" : (mediaClass !== "stopped" ? "media" : "clock"))

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "workspace") {
                var id = parseInt(event.data.trim())
                if (!isNaN(id)) bar.activeWorkspace = id
            }
        }
    }

    Component.onCompleted: {
        if (Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace)
            activeWorkspace = Hyprland.focusedMonitor.activeWorkspace.id
    }

    onMediaClassChanged: if (mediaClass === "playing") {
        mediaPreview = true
        mediaPreviewTimer.restart()
    }

    function showNotification(notification) {
        if (notification.lastGeneration) return
        activeNotification = notification
        notificationApp = notification.appName || "Notificação"
        notificationSummary = notification.summary || notification.appName || "Nova notificação"
        notificationBody = notification.body || ""
        notificationTimer.restart()
    }

    function refreshAudioDevices() {
        audioSinks = []
        if (!audioSinksProc.running) audioSinksProc.running = true
    }

    function setControlVolume(value) {
        controlVolume = Math.max(0, Math.min(100, value))
        pendingControlVolume = controlVolume
        controlVolumeTimer.restart()
    }

    NotificationServer {
        id: notificationServer
        bodyMarkupSupported: false
        onNotification: notification => bar.showNotification(notification)
    }

    Timer {
        id: notificationTimer
        interval: 6000
        repeat: false
        onTriggered: {
            bar.activeNotification = null
            bar.notificationSummary = ""
            bar.notificationBody = ""
        }
    }

    Timer {
        id: mediaPreviewTimer
        interval: 4500
        repeat: false
        onTriggered: bar.mediaPreview = false
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: bar.timeText = Qt.formatDateTime(new Date(), "HH:mm")
    }

    Timer {
        interval: 1500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!mediaProc.running) mediaProc.running = true
    }

    Process {
        id: mediaProc
        command: ["bash", "-c", "status=$(playerctl --player=%any status 2>/dev/null); pos=$(playerctl --player=%any position 2>/dev/null | cut -d. -f1); len=$(playerctl --player=%any metadata mpris:length 2>/dev/null); len=$((len / 1000000)); if [ \"$status\" = Playing ] || [ \"$status\" = Paused ]; then artist=$(playerctl --player=%any metadata artist 2>/dev/null); title=$(playerctl --player=%any metadata title 2>/dev/null); [ -n \"$title\" ] && echo \"$status|$artist — $title|$pos|$len\" || echo 'stopped||0|0'; else echo 'stopped||0|0'; fi"]
        stdout: SplitParser {
            onRead: data => {
                var parts = data.trim().split("|")
                bar.mediaClass = (parts[0] || "stopped").toLowerCase()
                bar.mediaText = parts[1] || ""
                bar.mediaPosition = parseInt(parts[2]) || 0
                bar.mediaLength = parseInt(parts[3]) || 0
            }
        }
    }

    Timer {
        interval: 60
        repeat: true
        running: bar.mode === "media" && bar.mediaClass === "playing"
        onTriggered: bar.wavePulse = (bar.wavePulse + 0.7) % (Math.PI * 2)
    }

    Process {
        id: mediaPlayPauseProc
        command: ["playerctl", "play-pause"]
        onExited: if (!mediaProc.running) mediaProc.running = true
    }
    Process { id: mediaNextProc; command: ["playerctl", "next"] }

    Timer {
        interval: 1000
        running: root.controlCenterVisible && root.controlCenterPage === "audio" && !bar.adjustingVolume
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!controlVolumeProc.running) controlVolumeProc.running = true
    }

    Process {
        id: controlVolumeProc
        command: ["bash", "-c", "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null); echo \"$(echo \"$vol\" | awk '{printf \"%.0f\", $2 * 100}')|$(echo \"$vol\" | grep -q MUTED && echo 1 || echo 0)\""]
        stdout: SplitParser { onRead: data => { var parts = data.trim().split("|"); bar.controlVolume = parseInt(parts[0]) || 0; bar.controlMuted = parts[1] === "1" } }
    }

    Process { id: controlVolumeSetProc; onExited: controlVolumeProc.running = true }
    Process { id: controlMuteProc; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]; onExited: controlVolumeProc.running = true }
    Process {
        id: audioSinksProc
        command: ["bash", "-c", "wpctl status 2>/dev/null | awk '/Audio$/{a=1} a&&/Sinks:/{s=1;next} a&&/Sources:/{s=0} s&&/[0-9]+\\./{ line=$0; isdef=(line ~ /\\*/)?\"1\":\"0\"; sub(/^[^0-9]*/,\"\",line); id=line+0; sub(/^[0-9]+\\. /,\"\",line); sub(/ *\\[vol:[^]]*\\]$/,\"\",line); sub(/ +$/,\"\",line); if (line != \"\") print id\"|\"line\"|\"isdef }'"]
        stdout: SplitParser {
            onRead: data => {
                var parts = data.trim().split("|")
                if (parts.length < 3) return
                var current = bar.audioSinks.slice()
                current.push({ id: parseInt(parts[0]), name: parts[1], isDefault: parts[2] === "1" })
                bar.audioSinks = current
            }
        }
    }
    Process { id: audioSinkSetProc; onExited: bar.refreshAudioDevices() }
    Process { id: systemActionProc }
    Timer {
        id: controlVolumeTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (controlVolumeSetProc.running) return
            controlVolumeSetProc.command = ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", bar.pendingControlVolume + "%"]
            controlVolumeSetProc.running = true
        }
    }
    Process {
        id: controlBtPowerProc
        command: ["bluetoothctl", "power", root.btEnabled ? "off" : "on"]
        onExited: root.refreshBluetooth()
    }

    Process {
        id: cavaProc
        running: bar.mode === "media" && bar.mediaClass === "playing"
        command: ["cava", "-p", Quickshell.env("HOME") + "/.config/cava/config_raw"]
        stdout: SplitParser {
            onRead: data => {
                var source = data.trim().split(";")
                var values = []
                for (var i = 0; i < 8; i++) values.push(Math.max(0.12, (parseInt(source[i]) || 0) / 255))
                bar.cavaValues = values
            }
        }
    }

    Rectangle {
        id: island
        anchors.top: parent.top
        anchors.topMargin: -1
        anchors.horizontalCenter: parent.horizontalCenter
        width: bar.islandWidth
        height: bar.mode === "clock" || (bar.mode === "media" && !bar.mediaOpen) ? 34 : (bar.mode === "control" ? (root.controlCenterPage === "home" ? 96 : (root.controlCenterPage === "audio" ? 322 : 242)) : 70)
        radius: 0
        color: "transparent"
        border.width: 0
        clip: true

        Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        layer.enabled: true
        layer.effect: DropShadow {
            horizontalOffset: 0
            verticalOffset: 5
            radius: 12
            samples: 25
            color: Qt.rgba(0, 0, 0, 0.5)
            transparentBorder: true
        }

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: parent.height - 8
            color: "#000000"
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 18
            radius: 9
            color: "#000000"
        }

        HoverHandler {
            id: islandHover
            onHoveredChanged: {
                if (hovered) controlLeaveTimer.stop()
                else if (root.controlCenterVisible) controlLeaveTimer.restart()
            }
        }
        Timer {
            id: controlLeaveTimer
            interval: 180
            repeat: false
            onTriggered: if (!islandHover.hovered) root.controlCenterVisible = false
        }

        Item {
            anchors.fill: parent
            anchors.margins: 12
            visible: bar.mode === "control" && root.controlCenterPage === "home"

            Grid {
                id: controlGrid
                anchors.fill: parent
                columns: 3
                columnSpacing: 8
                rowSpacing: 8

                Repeater {
                    model: [
                        { icon: "󰂯", title: "Bluetooth", detail: root.btPairedDevices.length + " dispositivos", enabled: root.btEnabled, open: function() { root.controlCenterPage = "bluetooth"; root.refreshBluetooth() } },
                        { icon: "󰕾", title: "Áudio", detail: "Volume e saída", enabled: true, open: function() { root.controlCenterPage = "audio"; bar.refreshAudioDevices() } },
                        { icon: "󰒓", title: "Sistema", detail: "Sessão e energia", enabled: true, open: function() { root.controlCenterPage = "system" } }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        width: (controlGrid.width - controlGrid.columnSpacing * 2) / 3
                        height: controlGrid.height
                        radius: 9
                        color: controlHover.containsMouse ? Qt.rgba(root.walColor5.r, root.walColor5.g, root.walColor5.b, 0.22) : "#18181b"

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 9
                            Text { text: modelData.icon; color: modelData.enabled ? root.walColor5 : root.walColor8; font.pixelSize: 20; font.family: "JetBrainsMono Nerd Font" }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: modelData.title; color: root.walForeground; font.bold: true; font.pixelSize: 11; font.family: "JetBrainsMono Nerd Font" }
                                Text { text: modelData.detail; color: root.walColor8; font.pixelSize: 9; font.family: "JetBrainsMono Nerd Font"; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                        }
                        MouseArea { id: controlHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: modelData.open() }
                    }
                }
            }
        }

        Item {
            anchors.fill: parent
            anchors.margins: 14
            visible: bar.mode === "control" && root.controlCenterPage !== "home"

            Text {
                id: backButton
                text: "󰁍"
                color: root.walColor5
                font.pixelSize: 18
                font.family: "JetBrainsMono Nerd Font"
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.controlCenterPage = "home" }
            }
            Text {
                anchors.left: backButton.right
                anchors.leftMargin: 10
                anchors.verticalCenter: backButton.verticalCenter
                text: root.controlCenterPage === "bluetooth" ? "Bluetooth" : (root.controlCenterPage === "audio" ? "Áudio" : "Sistema")
                color: root.walForeground
                font.bold: true
                font.pixelSize: 13
                font.family: "JetBrainsMono Nerd Font"
            }

            Item {
                anchors.top: backButton.bottom
                anchors.topMargin: 12
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                visible: root.controlCenterPage === "bluetooth"

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: 8
                    color: "#18181b"
                    Text { anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: root.btEnabled ? "Bluetooth ligado" : "Bluetooth desligado"; color: root.walForeground; font.pixelSize: 11; font.family: "JetBrainsMono Nerd Font" }
                    Text { anchors.right: parent.right; anchors.rightMargin: 76; anchors.verticalCenter: parent.verticalCenter; text: root.btScanning ? "Procurando..." : (root.btEnabled ? "Escanear" : "Ligar"); color: root.walColor5; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; MouseArea { anchors.fill: parent; enabled: !root.btScanning; onClicked: { if (root.btEnabled) root.scanBluetooth(); else controlBtPowerProc.running = true } } }
                    Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: root.btEnabled ? "Desligar" : "Ligar"; color: root.walColor5; font.pixelSize: 11; font.bold: true; font.family: "JetBrainsMono Nerd Font"; MouseArea { anchors.fill: parent; onClicked: controlBtPowerProc.running = true } }
                }
                ListView {
                    anchors.top: parent.top
                    anchors.topMargin: 52
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    clip: true
                    spacing: 5
                    model: root.btAvailableDevices.length > 0 ? root.btAvailableDevices : root.btPairedDevices
                    delegate: Rectangle {
                        required property var modelData
                        property bool isAvailable: modelData.connected === undefined
                        width: ListView.view.width
                        height: 38
                        radius: 8
                        color: "#18181b"
                        Text { anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 100; text: modelData.name; elide: Text.ElideRight; color: root.walForeground; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font" }
                        Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: isAvailable ? "Parear" : (modelData.connected ? "Desconectar" : "Conectar"); color: root.walColor5; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; MouseArea { anchors.fill: parent; onClicked: isAvailable ? root.pairBt(modelData.mac) : (modelData.connected ? root.disconnectBt(modelData.mac) : root.connectBt(modelData.mac)) } }
                    }
                }
            }

            Item {
                anchors.top: backButton.bottom
                anchors.topMargin: 12
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                visible: root.controlCenterPage === "audio"

                Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top; text: bar.controlMuted ? "󰝟" : "󰕾"; color: root.walColor5; font.pixelSize: 32; font.family: "JetBrainsMono Nerd Font" }
                Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top; anchors.topMargin: 42; text: bar.controlMuted ? "Mudo" : bar.controlVolume + "%"; color: root.walForeground; font.pixelSize: 12; font.bold: true; font.family: "JetBrainsMono Nerd Font" }
                Rectangle {
                    id: volumeTrack
                    anchors.top: parent.top
                    anchors.topMargin: 68
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 7
                    radius: 4
                    color: "#27272a"
                    Rectangle {
                        width: parent.width * bar.controlVolume / 100
                        height: parent.height
                        radius: 4
                        color: root.walColor5
                        Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        function setVolume(x) { bar.setControlVolume(Math.round(x * 100 / width)) }
                        onPressed: mouse => { bar.adjustingVolume = true; setVolume(mouse.x) }
                        onPositionChanged: mouse => { if (pressed) setVolume(mouse.x) }
                        onReleased: bar.adjustingVolume = false
                    }
                }
                Row {
                    anchors.top: parent.top
                    anchors.topMargin: 88
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 28
                    Text { text: "−"; color: root.walForeground; font.pixelSize: 24; MouseArea { anchors.fill: parent; onClicked: bar.setControlVolume(bar.controlVolume - 5) } }
                    Text { text: bar.controlMuted ? "󰝟" : "󰕾"; color: root.walColor5; font.pixelSize: 18; font.family: "JetBrainsMono Nerd Font"; MouseArea { anchors.fill: parent; onClicked: { bar.controlMuted = !bar.controlMuted; controlMuteProc.running = true } } }
                    Text { text: "+"; color: root.walForeground; font.pixelSize: 22; MouseArea { anchors.fill: parent; onClicked: bar.setControlVolume(bar.controlVolume + 5) } }
                }
                Text { anchors.top: parent.top; anchors.topMargin: 132; text: "Saídas de áudio"; color: root.walColor8; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font" }
                ListView {
                    anchors.top: parent.top
                    anchors.topMargin: 150
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    clip: true
                    spacing: 5
                    model: bar.audioSinks
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 36
                        radius: 8
                        color: modelData.isDefault ? Qt.rgba(root.walColor5.r, root.walColor5.g, root.walColor5.b, 0.2) : "#18181b"
                        Text { anchors.left: parent.left; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; text: modelData.name; elide: Text.ElideRight; color: root.walForeground; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font" }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { audioSinkSetProc.command = ["wpctl", "set-default", modelData.id.toString()]; audioSinkSetProc.running = true } }
                    }
                }
            }

            Grid {
                anchors.top: backButton.bottom
                anchors.topMargin: 12
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                visible: root.controlCenterPage === "system"
                columns: 3
                columnSpacing: 7
                rowSpacing: 7

                Repeater {
                    model: [
                        { icon: "󰌾", name: "Bloquear", command: ["loginctl", "lock-session"] },
                        { icon: "󰤄", name: "Suspender", command: ["systemctl", "suspend"] },
                        { icon: "󰍃", name: "Sair", command: ["hyprctl", "dispatch", "exit"] },
                        { icon: "󰜉", name: "Reiniciar", command: ["loginctl", "reboot"] },
                        { icon: "󰐥", name: "Desligar", command: ["loginctl", "poweroff"] }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: (parent.width - parent.columnSpacing * 2) / 3
                        height: (parent.height - parent.rowSpacing) / 2
                        radius: 8
                        color: systemHover.containsMouse ? Qt.rgba(root.walColor1.r, root.walColor1.g, root.walColor1.b, 0.22) : "#18181b"
                        Column {
                            anchors.centerIn: parent
                            spacing: 5
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: root.walColor1; font.pixelSize: 19; font.family: "JetBrainsMono Nerd Font" }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: root.walForeground; font.pixelSize: 9; font.family: "JetBrainsMono Nerd Font" }
                        }
                        MouseArea { id: systemHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { systemActionProc.command = modelData.command; systemActionProc.running = true } }
                    }
                }
            }
        }

        Text {
            id: clock
            anchors.centerIn: parent
            visible: bar.mode === "clock"
            text: bar.activeWorkspace + " · " + bar.timeText
            color: root.walForeground
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 13
            font.bold: true

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleControlCenter()
            }

        }

        Item {
            anchors.fill: parent
            visible: bar.mode === "media" && bar.mediaOpen

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Repeater {
                    model: 8
                    Rectangle {
                        width: 3
                        height: Math.max(8, (bar.cavaValues[index] + 0.18 + Math.sin(bar.wavePulse + index * 1.7) * 0.15) * 32)
                        radius: 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.walColor5
                        Behavior on height { NumberAnimation { duration: 80 } }
                    }
                }
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 78
                anchors.right: controls.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Text {
                    width: parent.width
                    text: bar.mediaText
                    elide: Text.ElideRight
                    color: root.walForeground
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 11
                    font.bold: true
                }
                Rectangle {
                    width: parent.width
                    height: 3
                    radius: 2
                    color: "#27272a"
                    Rectangle {
                        width: bar.mediaLength > 0 ? parent.width * bar.mediaPosition / bar.mediaLength : 0
                        height: parent.height
                        radius: 2
                        color: root.walColor2
                    }
                }
            }

            Row {
                id: controls
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Text { z: 2; text: bar.activeWorkspace + " · " + bar.timeText; color: root.walColor8; font.pixelSize: 11; font.bold: true; font.family: "JetBrainsMono Nerd Font"; MouseArea { z: 1; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleControlCenter() } }
                Text { text: bar.mediaClass === "playing" ? "" : ""; color: root.walForeground; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font"; MouseArea { anchors.fill: parent; onClicked: { bar.mediaClass = bar.mediaClass === "playing" ? "paused" : "playing"; mediaPlayPauseProc.running = true } } }
                Text { text: ""; color: root.walForeground; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font"; MouseArea { anchors.fill: parent; onClicked: mediaNextProc.running = true } }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: root.toggleMusic()
            }
        }

        Row {
            id: miniMedia
            anchors.centerIn: parent
            height: 34
            spacing: 3
            visible: bar.mode === "media" && !bar.mediaOpen
            Repeater {
                model: 6
                Rectangle {
                    width: 2
                    height: Math.max(7, (bar.cavaValues[index] + 0.18 + Math.sin(bar.wavePulse + index * 1.7) * 0.15) * 22)
                    radius: 1
                    y: (parent.height - height) / 2
                    color: root.walColor5
                    Behavior on height { NumberAnimation { duration: 60 } }
                }
            }
            Text {
                text: bar.activeWorkspace + " · " + bar.timeText
                y: (parent.height - height) / 2
                color: root.walForeground
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 12
                font.bold: true
                leftPadding: 7
            }
        }

        MouseArea {
            anchors.fill: miniMedia
            visible: bar.mode === "media" && !bar.mediaOpen
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleControlCenter()
        }

        Item {
            anchors.fill: parent
            visible: bar.mode === "notification"
            Row {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12
                Text { text: "󰂚"; color: root.walColor5; font.pixelSize: 22; font.family: "JetBrainsMono Nerd Font"; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    width: parent.width - 48
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text { width: parent.width; text: bar.notificationApp; elide: Text.ElideRight; color: root.walColor5; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font" }
                    Text { width: parent.width; text: bar.notificationSummary; elide: Text.ElideRight; color: root.walForeground; font.pixelSize: 12; font.bold: true; font.family: "JetBrainsMono Nerd Font" }
                    Text { width: parent.width; visible: text !== ""; text: bar.notificationBody; textFormat: Text.PlainText; elide: Text.ElideRight; color: Qt.rgba(root.walForeground.r, root.walForeground.g, root.walForeground.b, 0.65); font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font" }
                }
            }
            MouseArea { anchors.fill: parent; onClicked: { if (bar.activeNotification) bar.activeNotification.dismiss(); notificationTimer.stop(); bar.notificationSummary = "" } }
        }
    }
}
