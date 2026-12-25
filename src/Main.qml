import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 680
    minimumHeight: 500
    visible: true
    title: "Spin"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color surfaceColor: theme.light
        ? Qt.darker(theme.background, 1.05)
        : Qt.lighter(theme.background, 1.25)
    readonly property color mutedColor: theme.colors.muted || (theme.light ? "#6c6c75" : "#8b8b96")
    readonly property color borderColor: theme.colors.selection || (theme.light ? "#d4d4dc" : "#2e2e36")

    property bool drawerOpen: false
    // 0 = queue, 1 = chapters
    property int drawerTab: 0
    property bool scrubbing: false
    property real scrubValue: 0

    function pad2(n) {
        const s = Math.floor(n).toLocaleString(Qt.locale(), 'f', 0)
        return n < 10 ? (0).toLocaleString(Qt.locale(), 'f', 0) + s : s
    }

    function formatTime(ms) {
        // Read translator.language so time strings re-evaluate live on switch.
        const _lang = translator.language
        const total = Math.max(0, Math.floor(ms / 1000))
        const h = Math.floor(total / 3600)
        const m = Math.floor((total % 3600) / 60)
        const s = total % 60
        if (h > 0)
            return h.toLocaleString(Qt.locale(), 'f', 0) + ":" + pad2(m) + ":" + pad2(s)
        return m.toLocaleString(Qt.locale(), 'f', 0) + ":" + pad2(s)
    }

    function formatSpeed(speed) {
        const _lang = translator.language
        const text = (Math.round(speed * 100) % 100 === 0)
            ? speed.toLocaleString(Qt.locale(), 'f', 0)
            : (Math.round(speed * 100) % 10 === 0)
              ? speed.toLocaleString(Qt.locale(), 'f', 1)
              : speed.toLocaleString(Qt.locale(), 'f', 2)
        return text + "×"
    }

    function errorText() {
        switch (backend.errorCode) {
        case "no_audio_found":
            return qsTr("No supported audio files found")
        case "ffprobe_missing":
            return qsTr("ffprobe is missing; install ffmpeg for metadata and chapters")
        case "portal_unavailable":
            return qsTr("The desktop file chooser portal is not available")
        case "portal_listen_failed":
            return qsTr("Could not listen for the file chooser response")
        case "portal_failed":
            return qsTr("File chooser failed: %1").arg(backend.errorDetail)
        case "playback_error":
            return qsTr("Playback error: %1").arg(backend.errorDetail)
        default:
            return backend.errorDetail
        }
    }

    // Keyboard-first shortcuts (window context by default)
    Shortcut { sequence: "Space"; onActivated: backend.playPause() }
    Shortcut { sequence: "Left"; onActivated: backend.seekBy(-10000) }
    Shortcut { sequence: "Right"; onActivated: backend.seekBy(10000) }
    Shortcut { sequence: "Shift+Left"; onActivated: backend.seekBy(-30000) }
    Shortcut { sequence: "Shift+Right"; onActivated: backend.seekBy(30000) }
    Shortcut { sequence: "Up"; onActivated: backend.adjustVolume(0.05) }
    Shortcut { sequence: "Down"; onActivated: backend.adjustVolume(-0.05) }
    Shortcut { sequence: "M"; onActivated: backend.toggleMute() }
    Shortcut { sequence: "["; onActivated: backend.stepSpeed(-1) }
    Shortcut { sequence: "]"; onActivated: backend.stepSpeed(1) }
    Shortcut { sequence: "="; onActivated: backend.resetSpeed() }
    Shortcut { sequence: "N"; onActivated: backend.nextTrack() }
    Shortcut { sequence: "P"; onActivated: backend.previousTrack() }
    Shortcut { sequence: "Shift+N"; onActivated: backend.nextChapter() }
    Shortcut { sequence: "Shift+P"; onActivated: backend.previousChapter() }
    Shortcut { sequence: "O"; onActivated: backend.openFilesDialog() }
    Shortcut { sequence: "D"; onActivated: backend.openFolderDialog() }
    Shortcut {
        sequence: "L"
        onActivated: {
            if (win.drawerOpen && win.drawerTab === 0)
                win.drawerOpen = false
            else {
                win.drawerTab = 0
                win.drawerOpen = true
            }
        }
    }
    Shortcut {
        sequence: "C"
        onActivated: {
            if (win.drawerOpen && win.drawerTab === 1)
                win.drawerOpen = false
            else {
                win.drawerTab = 1
                win.drawerOpen = true
            }
        }
    }
    Shortcut { sequence: "R"; onActivated: backend.cycleRepeat() }
    Shortcut { sequence: "S"; onActivated: backend.toggleShuffle() }
    Shortcut { sequence: "T"; onActivated: backend.cycleSleepTimer() }
    Shortcut { sequence: "?"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut {
        sequence: "Escape"
        enabled: win.drawerOpen && !help.opened
        onActivated: win.drawerOpen = false
    }
    Shortcut {
        sequence: "Q"
        onActivated: {
            backend.saveState()
            Qt.quit()
        }
    }

    Item {
        id: root
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                color: "transparent"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    spacing: 10

                    Label {
                        text: "Spin"
                        font.pixelSize: 16
                        font.bold: true
                        color: theme.foreground
                    }

                    // Audio format badge
                    Rectangle {
                        visible: backend.hasTrack && backend.currentFormat !== ""
                        color: win.surfaceColor
                        border.color: win.borderColor
                        border.width: 1
                        radius: Math.min(4, theme.radius)
                        implicitWidth: formatLabel.implicitWidth + 12
                        implicitHeight: 22

                        Label {
                            id: formatLabel
                            anchors.centerIn: parent
                            text: backend.currentFormat
                            font.pixelSize: 10
                            font.bold: true
                            color: win.mutedColor
                        }
                    }

                    // Active sleep timer pill
                    Rectangle {
                        visible: backend.sleepRemainingSeconds > 0
                        color: theme.accent
                        radius: Math.min(4, theme.radius)
                        implicitWidth: sleepBadgeLabel.implicitWidth + 14
                        implicitHeight: 22

                        Label {
                            id: sleepBadgeLabel
                            anchors.centerIn: parent
                            text: qsTr("Sleep %1").arg(win.formatTime(backend.sleepRemainingSeconds * 1000))
                            font.pixelSize: 11
                            font.bold: true
                            color: theme.accentForeground
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: backend.cycleSleepTimer()
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ToolButton {
                        objectName: "openFilesButton"
                        text: qsTr("Open")
                        font.pixelSize: 12
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.openFilesDialog()
                    }

                    ToolButton {
                        objectName: "openFolderButton"
                        text: qsTr("Folder")
                        font.pixelSize: 12
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.openFolderDialog()
                    }

                    ToolButton {
                        objectName: "queueToggleButton"
                        text: win.drawerOpen
                              ? qsTr("Hide list")
                              : qsTr("%Ln tracks", "", backend.trackCount)
                        font.pixelSize: 12
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: win.drawerOpen = !win.drawerOpen
                    }

                    ToolButton {
                        objectName: "helpButton"
                        text: "?"
                        font.pixelSize: 13
                        font.bold: true
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: help.opened ? help.close() : help.open()
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: win.borderColor
                    opacity: 0.6
                }
            }

            // Error banner (translated live)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: backend.errorCode !== "" ? 38 : 0
                visible: backend.errorCode !== ""
                color: theme.colors.red || "#d13f52"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 12
                    spacing: 10

                    Label {
                        Layout.fillWidth: true
                        text: win.errorText()
                        color: "white"
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    ToolButton {
                        id: dismissErrorButton
                        text: qsTr("Dismiss")
                        font.pixelSize: 12
                        focusPolicy: Qt.NoFocus
                        contentItem: Label {
                            text: dismissErrorButton.text
                            font: dismissErrorButton.font
                            color: "white"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        onClicked: backend.clearError()
                    }
                }
            }

            // Center content: vinyl stage + collapsible queue/chapters drawer
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Vinyl stage
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 24
                        spacing: 14

                        Item { Layout.fillHeight: true }

                        VinylDisc {
                            id: vinyl
                            objectName: "vinyl"
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Math.min(parent.width - 20, 440)
                            Layout.preferredHeight: Math.min(parent.height - 140, 340)
                            Layout.minimumWidth: 220
                            Layout.minimumHeight: 200
                            spinning: backend.playing
                            hasTrack: backend.hasTrack
                            progress: backend.durationMs > 0
                                      ? Math.min(1, backend.positionMs / backend.durationMs)
                                      : 0
                            coverUrl: backend.currentCoverUrl
                            title: backend.currentTitle
                            artist: backend.currentArtist
                            accentColor: theme.accent
                            accentForeground: theme.accentForeground
                            lightTheme: theme.light
                            surfaceColor: win.surfaceColor
                            onClicked: {
                                if (backend.hasTrack)
                                    backend.playPause()
                                else
                                    backend.openFilesDialog()
                            }
                        }

                        // Metadata when a track is loaded
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 560
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 4
                            visible: backend.hasTrack

                            Label {
                                objectName: "trackTitle"
                                Layout.fillWidth: true
                                text: backend.currentTitle
                                font.pixelSize: 22
                                font.bold: true
                                color: theme.foreground
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            Label {
                                objectName: "trackSubtitle"
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: {
                                    const parts = []
                                    if (backend.currentArtist !== "")
                                        parts.push(backend.currentArtist)
                                    if (backend.currentAlbum !== "")
                                        parts.push(backend.currentAlbum)
                                    return parts.join(" · ")
                                }
                                font.pixelSize: 13
                                color: win.mutedColor
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            Label {
                                objectName: "chapterTitle"
                                Layout.fillWidth: true
                                visible: backend.chapterCount > 0 && backend.currentChapterTitle !== ""
                                text: qsTr("Chapter: %1").arg(backend.currentChapterTitle)
                                font.pixelSize: 12
                                color: theme.accent
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }
                        }

                        // Empty state prompt
                        ColumnLayout {
                            objectName: "emptyState"
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 12
                            visible: !backend.hasTrack

                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Drop audio files or press O to play")
                                font.pixelSize: 15
                                color: win.mutedColor
                            }

                            Button {
                                id: emptyOpenButton
                                objectName: "emptyOpenButton"
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Open audio")
                                highlighted: true
                                Material.roundedScale: theme.radius
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.openFilesDialog()
                                contentItem: Label {
                                    text: emptyOpenButton.text
                                    font: emptyOpenButton.font
                                    color: theme.accentForeground
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Queue & chapters side drawer
                Rectangle {
                    id: drawer
                    objectName: "drawer"
                    Layout.preferredWidth: win.drawerOpen ? 300 : 0
                    Layout.fillHeight: true
                    visible: win.drawerOpen
                    clip: true
                    color: win.surfaceColor

                    Rectangle {
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        width: 1
                        color: win.borderColor
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 1
                        spacing: 0

                        // Drawer tab switcher
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            Layout.minimumHeight: 42
                            Layout.maximumHeight: 42
                            Layout.fillHeight: false
                            spacing: 0

                            Button {
                                id: queueTabButton
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                flat: true
                                focusPolicy: Qt.NoFocus
                                text: qsTr("Queue")
                                onClicked: win.drawerTab = 0
                                contentItem: Label {
                                    text: queueTabButton.text
                                    font.pixelSize: 12
                                    font.bold: win.drawerTab === 0
                                    color: win.drawerTab === 0 ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    color: "transparent"
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 2
                                        color: win.drawerTab === 0 ? theme.accent : "transparent"
                                    }
                                }
                            }

                            Button {
                                id: chaptersTabButton
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                flat: true
                                focusPolicy: Qt.NoFocus
                                text: qsTr("Chapters")
                                onClicked: win.drawerTab = 1
                                contentItem: Label {
                                    text: chaptersTabButton.text
                                    font.pixelSize: 12
                                    font.bold: win.drawerTab === 1
                                    color: win.drawerTab === 1 ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    color: "transparent"
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 2
                                        color: win.drawerTab === 1 ? theme.accent : "transparent"
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: win.borderColor
                        }

                        StackLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            currentIndex: win.drawerTab

                            // Queue pane
                            Item {
                                ListView {
                                    id: queueList
                                    objectName: "queueList"
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    clip: true
                                    spacing: 2
                                    model: backend.tracks

                                    delegate: Rectangle {
                                        required property int index
                                        required property string title
                                        required property string artist
                                        required property string format
                                        required property double durationMs
                                        required property bool isCurrent

                                        width: ListView.view.width
                                        height: 50
                                        radius: Math.min(4, theme.radius)
                                        color: isCurrent ? win.borderColor : "transparent"

                                        Rectangle {
                                            visible: isCurrent
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            anchors.topMargin: 10
                                            anchors.bottomMargin: 10
                                            width: 3
                                            radius: 1
                                            color: theme.accent
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 6
                                            spacing: 6

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2

                                                Label {
                                                    Layout.fillWidth: true
                                                    text: title
                                                    font.pixelSize: 13
                                                    font.bold: isCurrent
                                                    color: isCurrent ? theme.foreground : theme.foreground
                                                    elide: Text.ElideRight
                                                }

                                                Label {
                                                    Layout.fillWidth: true
                                                    text: {
                                                        const parts = []
                                                        if (artist !== "")
                                                            parts.push(artist)
                                                        if (format !== "")
                                                            parts.push(format)
                                                        if (durationMs > 0)
                                                            parts.push(win.formatTime(durationMs))
                                                        return parts.join(" · ")
                                                    }
                                                    font.pixelSize: 11
                                                    color: win.mutedColor
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            ToolButton {
                                                text: "×"
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                padding: 0
                                                focusPolicy: Qt.NoFocus
                                                font.pixelSize: 15
                                                onClicked: backend.removeTrack(index)
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            anchors.rightMargin: 32
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.selectTrack(index, true)
                                        }
                                    }
                                }

                                Label {
                                    anchors.centerIn: parent
                                    width: parent.width - 32
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    visible: backend.trackCount === 0
                                    text: qsTr("No tracks queued")
                                    color: win.mutedColor
                                    font.pixelSize: 13
                                }
                            }

                            // Chapters pane
                            Item {
                                ListView {
                                    id: chapterList
                                    objectName: "chapterList"
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    clip: true
                                    spacing: 2
                                    model: backend.chapters

                                    delegate: Rectangle {
                                        required property int index
                                        required property string title
                                        required property double startMs
                                        required property bool isCurrent

                                        width: ListView.view.width
                                        height: 44
                                        radius: Math.min(4, theme.radius)
                                        color: isCurrent ? win.borderColor : "transparent"

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 8

                                            Label {
                                                Layout.fillWidth: true
                                                text: title
                                                font.pixelSize: 13
                                                font.bold: isCurrent
                                                color: isCurrent ? theme.accent : theme.foreground
                                                elide: Text.ElideRight
                                            }

                                            Label {
                                                text: win.formatTime(startMs)
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: backend.jumpToChapter(index)
                                        }
                                    }
                                }

                                Label {
                                    anchors.centerIn: parent
                                    width: parent.width - 32
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    visible: backend.chapterCount === 0
                                    text: qsTr("No chapters in this track")
                                    color: win.mutedColor
                                    font.pixelSize: 13
                                }
                            }
                        }

                        // Queue actions footer
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            Layout.fillHeight: false
                            color: win.borderColor
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            Layout.minimumHeight: 42
                            Layout.maximumHeight: 42
                            Layout.fillHeight: false
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 4
                            visible: win.drawerTab === 0

                            ToolButton {
                                text: qsTr("Add files")
                                font.pixelSize: 12
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.openFilesDialog()
                            }

                            ToolButton {
                                text: qsTr("Add folder")
                                font.pixelSize: 12
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.openFolderDialog()
                            }

                            Item { Layout.fillWidth: true }

                            ToolButton {
                                text: qsTr("Clear")
                                font.pixelSize: 12
                                enabled: backend.trackCount > 0
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.clearQueue()
                            }
                        }
                    }
                }
            }

            // Bottom transport console
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 112
                color: win.surfaceColor

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: win.borderColor
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 24
                    anchors.rightMargin: 24
                    anchors.topMargin: 10
                    anchors.bottomMargin: 12
                    spacing: 4

                    // Progress bar with elapsed/remaining times
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Label {
                            objectName: "elapsedLabel"
                            Layout.preferredWidth: 52
                            text: win.formatTime(win.scrubbing ? win.scrubValue : backend.positionMs)
                            font.pixelSize: 11
                            color: win.mutedColor
                            horizontalAlignment: Text.AlignLeft
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 24

                            Slider {
                                id: progressSlider
                                objectName: "progressSlider"
                                anchors.fill: parent
                                from: 0
                                to: backend.durationMs > 0 ? backend.durationMs : 1
                                value: win.scrubbing ? win.scrubValue : backend.positionMs
                                enabled: backend.hasTrack && backend.durationMs > 0
                                focusPolicy: Qt.NoFocus
                                onMoved: {
                                    win.scrubbing = true
                                    win.scrubValue = value
                                }
                                onPressedChanged: {
                                    if (!pressed && win.scrubbing) {
                                        win.scrubbing = false
                                        backend.seekTo(win.scrubValue)
                                    }
                                }
                            }
                        }

                        Label {
                            objectName: "remainingLabel"
                            Layout.preferredWidth: 56
                            text: backend.durationMs > 0
                                  ? "-" + win.formatTime(Math.max(0, backend.durationMs - (win.scrubbing ? win.scrubValue : backend.positionMs)))
                                  : win.formatTime(0)
                            font.pixelSize: 11
                            color: win.mutedColor
                            horizontalAlignment: Text.AlignRight
                        }
                    }

                    // Main playback controls row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        // Left cluster: playback speed and sleep timer
                        RowLayout {
                            Layout.preferredWidth: 210
                            spacing: 6

                            Button {
                                id: speedButton
                                objectName: "speedButton"
                                text: win.formatSpeed(backend.speed)
                                implicitHeight: 30
                                leftPadding: 10
                                rightPadding: 10
                                focusPolicy: Qt.NoFocus
                                Material.roundedScale: theme.radius
                                onClicked: backend.stepSpeed(1)
                                background: Rectangle {
                                    radius: Math.min(4, theme.radius)
                                    color: backend.speed !== 1.0 ? theme.accent : "transparent"
                                    border.color: backend.speed !== 1.0 ? theme.accent : win.borderColor
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: speedButton.text
                                    font.pixelSize: 12
                                    font.bold: backend.speed !== 1.0
                                    color: backend.speed !== 1.0 ? theme.accentForeground : theme.foreground
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.RightButton
                                    onClicked: backend.resetSpeed()
                                }
                            }

                            Button {
                                id: sleepButton
                                objectName: "sleepButton"
                                text: backend.sleepPresetMinutes > 0
                                      ? qsTr("%1m").arg(backend.sleepPresetMinutes.toLocaleString(Qt.locale(), 'f', 0))
                                      : qsTr("Sleep")
                                implicitHeight: 30
                                leftPadding: 10
                                rightPadding: 10
                                focusPolicy: Qt.NoFocus
                                Material.roundedScale: theme.radius
                                onClicked: backend.cycleSleepTimer()
                                background: Rectangle {
                                    radius: Math.min(4, theme.radius)
                                    color: backend.sleepRemainingSeconds > 0 ? win.borderColor : "transparent"
                                    border.color: win.borderColor
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: sleepButton.text
                                    font.pixelSize: 12
                                    color: backend.sleepRemainingSeconds > 0 ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        Item { Layout.fillWidth: true }

                        // Center cluster: shuffle, previous, play/pause, next, repeat
                        RowLayout {
                            spacing: 10

                            ToolButton {
                                id: shuffleButton
                                objectName: "shuffleButton"
                                text: qsTr("Shuffle")
                                implicitHeight: 34
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.toggleShuffle()
                                contentItem: Label {
                                    text: shuffleButton.text
                                    font.pixelSize: 11
                                    font.bold: backend.shuffle
                                    color: backend.shuffle ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            ToolButton {
                                objectName: "prevButton"
                                implicitWidth: 38
                                implicitHeight: 38
                                focusPolicy: Qt.NoFocus
                                enabled: backend.hasTrack
                                onClicked: backend.previousTrack()
                                contentItem: Canvas {
                                    property color fg: theme.foreground
                                    onFgChanged: requestPaint()
                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.fillStyle = fg
                                        ctx.globalAlpha = backend.hasTrack ? 0.9 : 0.35
                                        const cx = width / 2
                                        const cy = height / 2
                                        ctx.fillRect(cx - 7, cy - 6, 2.5, 12)
                                        ctx.beginPath()
                                        ctx.moveTo(cx + 7, cy - 6)
                                        ctx.lineTo(cx - 3, cy)
                                        ctx.lineTo(cx + 7, cy + 6)
                                        ctx.closePath()
                                        ctx.fill()
                                    }
                                }
                            }

                            // Primary circular Play/Pause button
                            Rectangle {
                                id: playButton
                                objectName: "playButton"
                                Layout.preferredWidth: 48
                                Layout.preferredHeight: 48
                                radius: 24
                                color: theme.accent
                                opacity: backend.hasTrack ? 1.0 : 0.5

                                Canvas {
                                    id: playGlyph
                                    anchors.centerIn: parent
                                    width: 22
                                    height: 22
                                    property bool isPlaying: backend.playing
                                    property color fg: theme.accentForeground
                                    onIsPlayingChanged: requestPaint()
                                    onFgChanged: requestPaint()
                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.fillStyle = fg
                                        if (isPlaying) {
                                            ctx.fillRect(5, 4, 4.2, 14)
                                            ctx.fillRect(12.8, 4, 4.2, 14)
                                        } else {
                                            ctx.beginPath()
                                            ctx.moveTo(7, 4)
                                            ctx.lineTo(18, 11)
                                            ctx.lineTo(7, 18)
                                            ctx.closePath()
                                            ctx.fill()
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: backend.playPause()
                                }
                            }

                            ToolButton {
                                objectName: "nextButton"
                                implicitWidth: 38
                                implicitHeight: 38
                                focusPolicy: Qt.NoFocus
                                enabled: backend.hasTrack
                                onClicked: backend.nextTrack()
                                contentItem: Canvas {
                                    property color fg: theme.foreground
                                    onFgChanged: requestPaint()
                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.fillStyle = fg
                                        ctx.globalAlpha = backend.hasTrack ? 0.9 : 0.35
                                        const cx = width / 2
                                        const cy = height / 2
                                        ctx.fillRect(cx + 4.5, cy - 6, 2.5, 12)
                                        ctx.beginPath()
                                        ctx.moveTo(cx - 7, cy - 6)
                                        ctx.lineTo(cx + 3, cy)
                                        ctx.lineTo(cx - 7, cy + 6)
                                        ctx.closePath()
                                        ctx.fill()
                                    }
                                }
                            }

                            ToolButton {
                                id: repeatButton
                                objectName: "repeatButton"
                                text: backend.repeatMode === 2
                                      ? qsTr("One")
                                      : backend.repeatMode === 1
                                        ? qsTr("All")
                                        : qsTr("Repeat")
                                implicitHeight: 34
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.cycleRepeat()
                                contentItem: Label {
                                    text: repeatButton.text
                                    font.pixelSize: 11
                                    font.bold: backend.repeatMode > 0
                                    color: backend.repeatMode > 0 ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Right cluster: mute + volume slider
                        RowLayout {
                            Layout.preferredWidth: 210
                            spacing: 6

                            Item { Layout.fillWidth: true }

                            ToolButton {
                                id: muteButton
                                objectName: "muteButton"
                                text: backend.muted || backend.volume <= 0.001
                                      ? qsTr("Muted")
                                      : qsTr("Vol")
                                implicitHeight: 30
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.toggleMute()
                                contentItem: Label {
                                    text: muteButton.text
                                    font.pixelSize: 11
                                    color: backend.muted ? theme.accent : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            Slider {
                                id: volumeSlider
                                objectName: "volumeSlider"
                                Layout.preferredWidth: 110
                                from: 0
                                to: 1
                                value: backend.muted ? 0 : backend.volume
                                focusPolicy: Qt.NoFocus
                                onMoved: backend.setVolume(value)
                            }
                        }
                    }
                }
            }
        }

        // Drag and drop files or folders anywhere onto the window
        DropArea {
            id: dropArea
            anchors.fill: parent
            onDropped: function(drop) {
                if (drop.hasUrls)
                    backend.openUrls(drop.urls, true)
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            visible: dropArea.containsDrag
            color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)
            border.width: 2
            border.color: theme.accent
            radius: theme.radius

            Label {
                anchors.centerIn: parent
                text: qsTr("Drop to play")
                font.pixelSize: 22
                font.bold: true
                color: theme.foreground
            }
        }
    }

    // Shortcuts help overlay
    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: win.borderColor
            border.width: 1
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Keyboard shortcuts")
                font.pixelSize: 16
                font.bold: true
                color: theme.foreground
            }

            GridLayout {
                columns: 2
                columnSpacing: 28
                rowSpacing: 8

                Repeater {
                    model: [
                        { keys: "Space", action: qsTr("Play or pause") },
                        { keys: "← / →", action: qsTr("Seek 10 seconds") },
                        { keys: "Shift + ← / →", action: qsTr("Seek 30 seconds") },
                        { keys: "↑ / ↓", action: qsTr("Adjust volume") },
                        { keys: "M", action: qsTr("Mute or unmute") },
                        { keys: "[ / ] / =", action: qsTr("Speed down, up, or reset") },
                        { keys: "N / P", action: qsTr("Next or previous track") },
                        { keys: "Shift + N / P", action: qsTr("Next or previous chapter") },
                        { keys: "O / D", action: qsTr("Open audio files or folder") },
                        { keys: "L / C", action: qsTr("Toggle queue or chapters") },
                        { keys: "R / S", action: qsTr("Cycle repeat or toggle shuffle") },
                        { keys: "T", action: qsTr("Cycle sleep timer") },
                        { keys: "?", action: qsTr("Show or hide the shortcuts") },
                        { keys: "Q", action: qsTr("Quit") }
                    ]
                    delegate: RowLayout {
                        required property var modelData
                        spacing: 12

                        Label {
                            Layout.preferredWidth: 100
                            text: modelData.keys
                            color: theme.accent
                            font.bold: true
                            font.pixelSize: 12
                        }
                        Label {
                            Layout.fillWidth: true
                            text: modelData.action
                            font.pixelSize: 12
                            color: theme.foreground
                        }
                    }
                }
            }
        }
    }
}
