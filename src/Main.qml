import QtQuick
import QtQuick.Controls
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

    palette.window: theme.background
    palette.windowText: theme.foreground
    palette.base: win.surfaceColor
    palette.text: theme.foreground
    palette.button: win.surfaceColor
    palette.buttonText: theme.foreground
    palette.highlight: win.activeAccent
    palette.highlightedText: win.activeAccentForeground
    palette.mid: win.borderColor
    palette.placeholderText: win.mutedColor

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool audiobookMode: backend.hasTrack && (
        backend.layoutMode === 2
        || (backend.layoutMode === 0 && backend.currentIsAudiobook)
    )
    readonly property bool useCoverColors: win.audiobookMode && backend.matchCoverColors && backend.hasCoverColors
    property color activeAccent: win.useCoverColors
        ? backend.coverAccent
        : theme.accent
    readonly property color activeAccentForeground: win.relativeLuminance(win.activeAccent) > 0.179
        ? "#000000"
        : "#ffffff"
    property color activeBackdrop: win.useCoverColors
        ? backend.coverBackdrop
        : theme.background
    readonly property color surfaceColor: theme.light
        ? Qt.darker(theme.background, 1.05)
        : Qt.lighter(theme.background, 1.25)
    readonly property color mutedColor: theme.colors.muted || (theme.light ? "#6c6c75" : "#8b8b96")
    readonly property color borderColor: theme.colors.selection || (theme.light ? "#d4d4dc" : "#2e2e36")

    Behavior on activeAccent { ColorAnimation { duration: 320 } }
    Behavior on activeBackdrop { ColorAnimation { duration: 360 } }

    function relativeLuminance(c) {
        function lin(v) {
            return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    function chapterProgress() {
        const start = backend.currentChapterStartMs
        const end = backend.currentChapterEndMs
        if (end <= start)
            return 0
        return Math.max(0, Math.min(1, (backend.positionMs - start) / (end - start)))
    }

    function chapterRemainingMs() {
        const end = backend.currentChapterEndMs
        if (end <= 0)
            return 0
        return Math.max(0, end - backend.positionMs)
    }

    property bool bookshelfOpen: false
    property var expandedBooks: ({})
    property bool drawerOpen: false
    // 0 = queue, 1 = chapters
    property int drawerTab: 0
    property bool scrubbing: false
    property real scrubValue: 0

    function isBookExpanded(path, isCurrent) {
        if (win.expandedBooks.hasOwnProperty(path))
            return win.expandedBooks[path]
        return isCurrent
    }

    function toggleBookExpanded(path, isCurrent) {
        const next = Object.assign({}, win.expandedBooks)
        next[path] = !win.isBookExpanded(path, isCurrent)
        win.expandedBooks = next
    }

    function pathBaseName(path) {
        if (!path)
            return ""
        const trimmed = path.replace(/\/+$/, "")
        const idx = trimmed.lastIndexOf("/")
        return idx >= 0 ? trimmed.slice(idx + 1) : trimmed
    }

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

    // Shared window actions (single source of truth for menus and shortcuts).
    // Breeze's IconLabelShortcutContent reads action.shortcut to display
    // native right-aligned shortcut text in menus automatically.
    Action {
        id: openFilesAction
        text: qsTr("Open Files…")
        icon.name: "document-open"
        shortcut: "O"
        onTriggered: backend.openFilesDialog()
    }
    Action {
        id: openFolderAction
        text: qsTr("Open Folder…")
        icon.name: "folder-open"
        shortcut: "D"
        onTriggered: backend.openFolderDialog()
    }
    Action {
        id: clearQueueAction
        text: qsTr("Clear Queue")
        icon.name: "edit-clear-list"
        enabled: backend.trackCount > 0
        onTriggered: backend.clearQueue()
    }
    Action {
        id: quitAction
        text: qsTr("Quit")
        icon.name: "application-exit"
        shortcut: "Q"
        onTriggered: {
            backend.saveState()
            Qt.quit()
        }
    }
    Action {
        id: playPauseAction
        text: backend.playing ? qsTr("Pause") : qsTr("Play")
        icon.name: backend.playing ? "media-playback-pause" : "media-playback-start"
        enabled: backend.hasTrack || backend.trackCount > 0
        shortcut: "Space"
        onTriggered: backend.playPause()
    }
    Action {
        id: stopAction
        text: qsTr("Stop")
        icon.name: "media-playback-stop"
        enabled: backend.hasTrack
        onTriggered: backend.stop()
    }
    Action {
        id: prevTrackAction
        text: qsTr("Previous Track")
        icon.name: "media-skip-backward"
        enabled: backend.hasTrack
        shortcut: "P"
        onTriggered: backend.previousTrack()
    }
    Action {
        id: nextTrackAction
        text: qsTr("Next Track")
        icon.name: "media-skip-forward"
        enabled: backend.hasTrack
        shortcut: "N"
        onTriggered: backend.nextTrack()
    }
    Action {
        id: prevChapterAction
        text: qsTr("Previous Chapter")
        enabled: backend.hasTrack
        shortcut: "Shift+P"
        onTriggered: backend.previousChapter()
    }
    Action {
        id: nextChapterAction
        text: qsTr("Next Chapter")
        enabled: backend.hasTrack
        shortcut: "Shift+N"
        onTriggered: backend.nextChapter()
    }
    Action {
        id: sleepTimerAction
        text: qsTr("Cycle Sleep Timer")
        shortcut: "T"
        onTriggered: backend.cycleSleepTimer()
    }
    Action {
        id: speedUpAction
        text: qsTr("Speed Up")
        shortcut: "]"
        onTriggered: backend.stepSpeed(1)
    }
    Action {
        id: speedDownAction
        text: qsTr("Speed Down")
        shortcut: "["
        onTriggered: backend.stepSpeed(-1)
    }
    Action {
        id: resetSpeedAction
        text: qsTr("Reset Speed")
        shortcut: "="
        onTriggered: backend.resetSpeed()
    }
    Action {
        id: bookshelfAction
        text: qsTr("Bookshelf")
        shortcut: "B"
        onTriggered: win.bookshelfOpen = !win.bookshelfOpen
    }
    Action {
        id: queueDrawerAction
        text: qsTr("Queue")
        shortcut: "L"
        onTriggered: {
            if (win.drawerOpen && win.drawerTab === 0)
                win.drawerOpen = false
            else {
                win.drawerTab = 0
                win.drawerOpen = true
            }
        }
    }
    Action {
        id: chaptersDrawerAction
        text: qsTr("Chapters")
        shortcut: "C"
        onTriggered: {
            if (win.drawerOpen && win.drawerTab === 1)
                win.drawerOpen = false
            else {
                win.drawerTab = 1
                win.drawerOpen = true
            }
        }
    }
    Action {
        id: settingsAction
        text: qsTr("Configure Spin…")
        icon.name: "configure"
        shortcut: "Ctrl+,"
        onTriggered: settingsDialog.opened ? settingsDialog.close() : settingsDialog.open()
    }
    Action {
        id: shortcutsAction
        text: qsTr("Keyboard Shortcuts")
        icon.name: "help-contents"
        shortcut: "?"
        onTriggered: help.opened ? help.close() : help.open()
    }
    Action {
        id: aboutAction
        text: qsTr("About Spin")
        icon.name: "help-about"
        onTriggered: aboutDialog.opened ? aboutDialog.close() : aboutDialog.open()
    }

    // Single sleek Elisa-style application menu (no full-width MenuBar strip).
    Menu {
        id: appMenu
        objectName: "menuBar"
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        MenuItem { action: openFilesAction }
        MenuItem { action: openFolderAction }
        Menu {
            title: qsTr("Recent Files")
            MenuItem {
                visible: backend.recentFiles.length === 0
                enabled: false
                text: qsTr("No recent files")
            }
            Repeater {
                model: backend.recentFiles
                delegate: MenuItem {
                    required property string modelData
                    text: win.pathBaseName(modelData)
                    icon.name: "audio-x-generic"
                    ToolTip.visible: hovered
                    ToolTip.text: modelData
                    onTriggered: backend.openRecentFile(modelData)
                }
            }
            MenuSeparator {
                visible: backend.recentFiles.length > 0
            }
            MenuItem {
                visible: backend.recentFiles.length > 0
                text: qsTr("Clear Recent Files")
                icon.name: "edit-clear-history"
                onTriggered: backend.clearRecentFiles()
            }
        }
        Menu {
            title: qsTr("Recent Folders")
            MenuItem {
                visible: backend.recentFolders.length === 0
                enabled: false
                text: qsTr("No recent folders")
            }
            Repeater {
                model: backend.recentFolders
                delegate: MenuItem {
                    required property string modelData
                    text: win.pathBaseName(modelData)
                    icon.name: "folder-open"
                    ToolTip.visible: hovered
                    ToolTip.text: modelData
                    onTriggered: backend.openRecentFolder(modelData)
                }
            }
            MenuSeparator {
                visible: backend.recentFolders.length > 0
            }
            MenuItem {
                visible: backend.recentFolders.length > 0
                text: qsTr("Clear Recent Folders")
                icon.name: "edit-clear-history"
                onTriggered: backend.clearRecentFolders()
            }
        }
        MenuItem { action: clearQueueAction }
        MenuSeparator {}
        MenuItem {
            id: bookshelfMenuItem
            action: bookshelfAction
            checkable: true
            Binding {
                target: bookshelfMenuItem
                property: "checked"
                value: win.bookshelfOpen
            }
        }
        MenuItem {
            id: queueMenuItem
            action: queueDrawerAction
            checkable: true
            Binding {
                target: queueMenuItem
                property: "checked"
                value: win.drawerOpen && win.drawerTab === 0
            }
        }
        MenuItem {
            id: chaptersMenuItem
            action: chaptersDrawerAction
            checkable: true
            Binding {
                target: chaptersMenuItem
                property: "checked"
                value: win.drawerOpen && win.drawerTab === 1
            }
        }
        Menu {
            title: qsTr("Player layout")
            MenuItem {
                id: layoutAutoItem
                text: qsTr("Auto Layout")
                checkable: true
                autoExclusive: true
                onTriggered: backend.setLayoutMode(0)
                Binding {
                    target: layoutAutoItem
                    property: "checked"
                    value: backend.layoutMode === 0
                }
            }
            MenuItem {
                id: layoutVinylItem
                text: qsTr("Vinyl Layout")
                checkable: true
                autoExclusive: true
                onTriggered: backend.setLayoutMode(1)
                Binding {
                    target: layoutVinylItem
                    property: "checked"
                    value: backend.layoutMode === 1
                }
            }
            MenuItem {
                id: layoutBookItem
                text: qsTr("Book Layout")
                checkable: true
                autoExclusive: true
                onTriggered: backend.setLayoutMode(2)
                Binding {
                    target: layoutBookItem
                    property: "checked"
                    value: backend.layoutMode === 2
                }
            }
        }
        Menu {
            title: qsTr("Controls")
            MenuItem { action: stopAction }
            MenuItem { action: prevChapterAction }
            MenuItem { action: nextChapterAction }
            MenuSeparator {}
            Menu {
                title: qsTr("Shuffle")
                MenuItem {
                    id: shuffleOnItem
                    text: qsTr("On")
                    checkable: true
                    autoExclusive: true
                    onTriggered: if (!backend.shuffle) backend.toggleShuffle()
                    Binding {
                        target: shuffleOnItem
                        property: "checked"
                        value: backend.shuffle
                    }
                }
                MenuItem {
                    id: shuffleOffItem
                    text: qsTr("Off")
                    checkable: true
                    autoExclusive: true
                    onTriggered: if (backend.shuffle) backend.toggleShuffle()
                    Binding {
                        target: shuffleOffItem
                        property: "checked"
                        value: !backend.shuffle
                    }
                }
            }
            Menu {
                title: qsTr("Repeat")
                MenuItem {
                    id: repeatAllItem
                    text: qsTr("All tracks")
                    checkable: true
                    autoExclusive: true
                    onTriggered: {
                        let guard = 0
                        while (backend.repeatMode !== 1 && guard++ < 3)
                            backend.cycleRepeat()
                    }
                    Binding {
                        target: repeatAllItem
                        property: "checked"
                        value: backend.repeatMode === 1
                    }
                }
                MenuItem {
                    id: repeatOneItem
                    text: qsTr("Current track")
                    checkable: true
                    autoExclusive: true
                    onTriggered: {
                        let guard = 0
                        while (backend.repeatMode !== 2 && guard++ < 3)
                            backend.cycleRepeat()
                    }
                    Binding {
                        target: repeatOneItem
                        property: "checked"
                        value: backend.repeatMode === 2
                    }
                }
                MenuItem {
                    id: repeatOffItem
                    text: qsTr("Off")
                    checkable: true
                    autoExclusive: true
                    onTriggered: {
                        let guard = 0
                        while (backend.repeatMode !== 0 && guard++ < 3)
                            backend.cycleRepeat()
                    }
                    Binding {
                        target: repeatOffItem
                        property: "checked"
                        value: backend.repeatMode === 0
                    }
                }
            }
            MenuSeparator {}
            MenuItem { action: speedUpAction }
            MenuItem { action: speedDownAction }
            MenuItem { action: resetSpeedAction }
            MenuItem { action: sleepTimerAction }
        }
        MenuSeparator {}
        MenuItem { action: settingsAction }
        MenuItem { action: shortcutsAction }
        MenuSeparator {}
        MenuItem { action: aboutAction }
        MenuSeparator {}
        MenuItem { action: quitAction }
    }

    // Additional keyboard shortcuts not exposed as menu items
    Shortcut { sequence: "Left"; onActivated: backend.seekBy(-10000) }
    Shortcut { sequence: "Right"; onActivated: backend.seekBy(10000) }
    Shortcut { sequence: "Shift+Left"; onActivated: backend.seekBy(-30000) }
    Shortcut { sequence: "Shift+Right"; onActivated: backend.seekBy(30000) }
    Shortcut { sequence: "Up"; onActivated: backend.adjustVolume(0.05) }
    Shortcut { sequence: "Down"; onActivated: backend.adjustVolume(-0.05) }
    Shortcut { sequence: "R"; onActivated: backend.cycleRepeat() }
    Shortcut { sequence: "S"; onActivated: backend.toggleShuffle() }
    Shortcut { sequence: "M"; onActivated: backend.toggleMute() }
    Shortcut {
        sequence: "Escape"
        enabled: (win.drawerOpen || win.bookshelfOpen) && !help.opened && !settingsDialog.opened && !aboutDialog.opened
        onActivated: {
            if (win.drawerOpen)
                win.drawerOpen = false
            else if (win.bookshelfOpen)
                win.bookshelfOpen = false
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

            // Center content: collapsible left bookshelf + vinyl/audiobook stage + right queue/chapters drawer
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Collapsible left Bookshelf sidebar listing all audiobooks sorted into chapters
                Rectangle {
                    id: bookshelfDrawer
                    objectName: "bookshelfDrawer"
                    Layout.preferredWidth: win.bookshelfOpen ? 280 : 0
                    Layout.fillHeight: true
                    visible: Layout.preferredWidth > 1
                    clip: true
                    color: win.surfaceColor

                    Behavior on Layout.preferredWidth {
                        NumberAnimation {
                            duration: 200
                            easing.type: Easing.OutCubic
                        }
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: 1
                        color: win.borderColor
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.rightMargin: 1
                        spacing: 0

                        // Bookshelf header
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            Layout.leftMargin: 14
                            Layout.rightMargin: 6
                            spacing: 8

                            Label {
                                text: qsTr("Bookshelf")
                                font.pixelSize: 13
                                font.bold: true
                                color: theme.foreground
                            }

                            Rectangle {
                                visible: backend.audiobookCount > 0
                                radius: 8
                                color: Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b,
                                               theme.light ? 0.16 : 0.24)
                                implicitWidth: bookCountLabel.implicitWidth + 12
                                implicitHeight: 18

                                Label {
                                    id: bookCountLabel
                                    anchors.centerIn: parent
                                    text: backend.audiobookCount.toLocaleString(Qt.locale(), 'f', 0)
                                    font.pixelSize: 10
                                    font.bold: true
                                    color: win.activeAccent
                                }
                            }

                            Item { Layout.fillWidth: true }

                            ToolButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                padding: 0
                                focusPolicy: Qt.NoFocus
                                icon.name: "window-close"
                                icon.width: 14
                                icon.height: 14
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Hide bookshelf")
                                onClicked: win.bookshelfOpen = false
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: win.borderColor
                        }

                        // Scrollable audiobook shelf with expandable sorted chapters
                        ScrollView {
                            id: bookshelfScroll
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: backend.audiobookCount > 0
                            clip: true
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                            ColumnLayout {
                                width: bookshelfScroll.availableWidth
                                spacing: 6

                                Item { Layout.preferredHeight: 2 }

                                Repeater {
                                    model: backend.bookshelf

                                    delegate: ColumnLayout {
                                        id: bookGroup
                                        required property var modelData
                                        readonly property bool expanded: win.isBookExpanded(modelData.path, modelData.isCurrent)
                                        readonly property real progress: modelData.durationMs > 0
                                            ? Math.max(0, Math.min(1, modelData.positionMs / modelData.durationMs))
                                            : 0

                                        Layout.fillWidth: true
                                        Layout.leftMargin: 8
                                        Layout.rightMargin: 8
                                        spacing: 2

                                        // Audiobook shelf card
                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: bookRow.implicitHeight + 16
                                            radius: Math.max(6, theme.radius + 2)
                                            color: modelData.isCurrent
                                                   ? Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b,
                                                             theme.light ? 0.14 : 0.18)
                                                   : (bookHover.containsMouse
                                                      ? (theme.light ? Qt.rgba(0, 0, 0, 0.04) : Qt.rgba(255, 255, 255, 0.05))
                                                      : "transparent")
                                            border.color: modelData.isCurrent
                                                          ? Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b, 0.45)
                                                          : "transparent"
                                            border.width: 1

                                            RowLayout {
                                                id: bookRow
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 10

                                                // Mini book cover thumbnail
                                                Item {
                                                    Layout.preferredWidth: 34
                                                    Layout.preferredHeight: 44

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        radius: 3
                                                        color: Qt.darker(win.activeAccent, 1.6)
                                                        visible: miniCover.status !== Image.Ready

                                                        Rectangle {
                                                            anchors.left: parent.left
                                                            anchors.top: parent.top
                                                            anchors.bottom: parent.bottom
                                                            width: 4
                                                            radius: 2
                                                            color: Qt.rgba(0, 0, 0, 0.25)
                                                        }
                                                    }

                                                    Image {
                                                        id: miniCover
                                                        anchors.fill: parent
                                                        source: bookGroup.modelData.coverUrl
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        smooth: true
                                                        mipmap: true
                                                        visible: status === Image.Ready
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2

                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: bookGroup.modelData.title
                                                        font.pixelSize: 12
                                                        font.bold: bookGroup.modelData.isCurrent
                                                        color: theme.foreground
                                                        elide: Text.ElideRight
                                                        maximumLineCount: 2
                                                        wrapMode: Text.WordWrap
                                                    }

                                                    Label {
                                                        Layout.fillWidth: true
                                                        visible: text !== ""
                                                        text: bookGroup.modelData.artist
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                        elide: Text.ElideRight
                                                    }

                                                    // Mini progress bar
                                                    Rectangle {
                                                        Layout.fillWidth: true
                                                        Layout.topMargin: 2
                                                        visible: bookGroup.progress > 0
                                                        height: 3
                                                        radius: 1.5
                                                        color: theme.light
                                                               ? Qt.rgba(0, 0, 0, 0.10)
                                                               : Qt.rgba(255, 255, 255, 0.14)

                                                        Rectangle {
                                                            anchors.left: parent.left
                                                            anchors.top: parent.top
                                                            anchors.bottom: parent.bottom
                                                            width: parent.width * bookGroup.progress
                                                            radius: 1.5
                                                            color: win.activeAccent
                                                        }
                                                    }
                                                }

                                                ToolButton {
                                                    implicitWidth: 24
                                                    implicitHeight: 24
                                                    padding: 0
                                                    focusPolicy: Qt.NoFocus
                                                    icon.name: bookGroup.expanded ? "go-down" : (win.rightToLeft ? "go-previous" : "go-next")
                                                    icon.width: 14
                                                    icon.height: 14
                                                    onClicked: win.toggleBookExpanded(bookGroup.modelData.path, bookGroup.modelData.isCurrent)
                                                }
                                            }

                                            MouseArea {
                                                id: bookHover
                                                anchors.fill: parent
                                                anchors.rightMargin: 32
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!bookGroup.modelData.isCurrent)
                                                        backend.selectTrack(bookGroup.modelData.trackIndex, true)
                                                    win.toggleBookExpanded(bookGroup.modelData.path, bookGroup.modelData.isCurrent)
                                                }
                                            }
                                        }

                                        // Nested chapters sorted chronologically
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 18
                                            visible: bookGroup.expanded
                                            spacing: 1

                                            Repeater {
                                                model: bookGroup.modelData.chapters

                                                delegate: Rectangle {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 32
                                                    radius: Math.min(4, theme.radius)
                                                    color: modelData.isCurrent
                                                           ? win.borderColor
                                                           : (chArea.containsMouse
                                                              ? (theme.light ? Qt.rgba(0, 0, 0, 0.04) : Qt.rgba(255, 255, 255, 0.05))
                                                              : "transparent")

                                                    // Vertical shelf connector line
                                                    Rectangle {
                                                        anchors.left: parent.left
                                                        anchors.top: parent.top
                                                        anchors.bottom: parent.bottom
                                                        width: 2
                                                        color: modelData.isCurrent ? win.activeAccent : win.borderColor
                                                        opacity: modelData.isCurrent ? 1.0 : 0.45
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 8
                                                        spacing: 6

                                                        Label {
                                                            Layout.fillWidth: true
                                                            text: modelData.title
                                                            font.pixelSize: 11
                                                            font.bold: modelData.isCurrent
                                                            color: modelData.isCurrent ? win.activeAccent : theme.foreground
                                                            elide: Text.ElideRight
                                                        }

                                                        Label {
                                                            text: win.formatTime(modelData.startMs)
                                                            font.pixelSize: 10
                                                            color: win.mutedColor
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: chArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: backend.playBookChapter(bookGroup.modelData.trackIndex, modelData.index)
                                                    }
                                                }
                                            }

                                            Label {
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 10
                                                Layout.topMargin: 4
                                                Layout.bottomMargin: 4
                                                visible: bookGroup.modelData.chapterCount === 0
                                                text: qsTr("No chapters in this track")
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                            }
                                        }
                                    }
                                }

                                Item { Layout.preferredHeight: 6 }
                            }
                        }

                        // Empty bookshelf state
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.margins: 18
                            visible: backend.audiobookCount === 0
                            spacing: 10

                            Item { Layout.fillHeight: true }

                            Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: qsTr("No audiobooks yet")
                                font.bold: true
                                color: theme.foreground
                            }

                            Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: qsTr("Open an audiobook file or folder to see it on your shelf.")
                                font.pixelSize: 12
                                color: win.mutedColor
                            }

                            Button {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Add Files…")
                                onClicked: backend.openFilesDialog()
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // Dynamic stage: spinning vinyl for music, hardcover book layout for audiobooks
                Item {
                    id: stage
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    // Floating top-left bookshelf toggle button
                    ToolButton {
                        id: bookshelfButton
                        objectName: "bookshelfButton"
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.topMargin: 8
                        anchors.leftMargin: 10
                        z: 20
                        implicitWidth: 34
                        implicitHeight: 34
                        focusPolicy: Qt.NoFocus
                        icon.name: "view-list-details"
                        icon.width: 18
                        icon.height: 18
                        icon.color: win.bookshelfOpen ? win.activeAccent : theme.foreground
                        Accessible.name: qsTr("Bookshelf")
                        ToolTip.visible: hovered
                        ToolTip.text: win.bookshelfOpen ? qsTr("Hide bookshelf") : qsTr("Show bookshelf")
                        onClicked: win.bookshelfOpen = !win.bookshelfOpen
                    }

                    // Single floating Elisa-style hamburger menu button
                    ToolButton {
                        id: appMenuButton
                        objectName: "appMenuButton"
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 8
                        anchors.rightMargin: 10
                        z: 20
                        implicitWidth: 34
                        implicitHeight: 34
                        focusPolicy: Qt.NoFocus
                        icon.name: "application-menu"
                        icon.width: 18
                        icon.height: 18
                        icon.color: theme.foreground
                        down: appMenu.opened || pressed
                        Accessible.name: qsTr("Application menu")
                        ToolTip.visible: hovered && !appMenu.opened
                        ToolTip.text: qsTr("Menu")
                        onClicked: {
                            if (appMenu.opened)
                                appMenu.close()
                            else
                                appMenu.popup(appMenuButton, 0, appMenuButton.height)
                        }
                    }

                    // Soft ambient cover-matched backdrop when playing an audiobook
                    Rectangle {
                        anchors.fill: parent
                        opacity: win.useCoverColors ? (theme.light ? 0.14 : 0.42) : 0
                        Behavior on opacity { NumberAnimation { duration: 360 } }
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: win.activeBackdrop }
                            GradientStop { position: 0.65; color: Qt.rgba(win.activeBackdrop.r, win.activeBackdrop.g, win.activeBackdrop.b, 0.35) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    // Vinyl stage (default / music mode / empty state)
                    ColumnLayout {
                        id: vinylStage
                        anchors.fill: parent
                        anchors.margins: 24
                        spacing: 14
                        visible: opacity > 0.01
                        opacity: win.audiobookMode ? 0 : 1
                        scale: win.audiobookMode ? 0.96 : 1.0
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

                        Item { Layout.fillHeight: true }

                        VinylDisc {
                            id: vinyl
                            objectName: "vinyl"
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Math.min(parent.width - 20, 440)
                            Layout.preferredHeight: Math.min(parent.height - 140, 340)
                            Layout.minimumWidth: 220
                            Layout.minimumHeight: 200
                            spinning: backend.playing && !win.audiobookMode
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
                                text: qsTr("Open Audio")
                                highlighted: true
                                focusPolicy: Qt.NoFocus
                                leftPadding: 18
                                rightPadding: 18
                                topPadding: 9
                                bottomPadding: 9
                                onClicked: backend.openFilesDialog()
                                background: Rectangle {
                                    radius: theme.radius
                                    color: emptyOpenButton.down
                                           ? Qt.darker(theme.accent, 1.15)
                                           : emptyOpenButton.hovered
                                             ? Qt.lighter(theme.accent, 1.08)
                                             : theme.accent
                                }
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

                    // Cover-matched audiobook layout
                    Item {
                        id: bookStage
                        objectName: "audiobookStage"
                        anchors.fill: parent
                        visible: opacity > 0.01
                        opacity: win.audiobookMode ? 1 : 0
                        scale: win.audiobookMode ? 1.0 : 0.97
                        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                        readonly property bool stacked: width < 680

                        GridLayout {
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 56, bookStage.stacked ? 420 : 860)
                            height: Math.min(parent.height - 40, bookStage.stacked ? parent.height - 40 : 420)
                            columns: bookStage.stacked ? 1 : 2
                            columnSpacing: 40
                            rowSpacing: 18

                            // Left: Hardcover book with spine, stacked pages & bookmark ribbon
                            BookCover {
                                id: bookCover
                                objectName: "bookCover"
                                Layout.alignment: bookStage.stacked ? Qt.AlignHCenter : (Qt.AlignVCenter | Qt.AlignHCenter)
                                Layout.preferredWidth: bookStage.stacked ? Math.min(220, parent.width * 0.62) : Math.min(300, stage.width * 0.36)
                                Layout.preferredHeight: bookStage.stacked ? Math.min(220, parent.height * 0.44) : Math.min(336, stage.height - 96)
                                playing: backend.playing
                                progress: backend.durationMs > 0
                                          ? Math.min(1, backend.positionMs / backend.durationMs)
                                          : 0
                                coverUrl: backend.currentCoverUrl
                                title: backend.currentTitle
                                artist: backend.currentArtist
                                accentColor: win.activeAccent
                                accentForeground: win.activeAccentForeground
                                lightTheme: theme.light
                                onClicked: backend.playPause()
                            }

                            // Right: Editorial book jacket metadata & chapter progress
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 14

                                // Audiobook badge row
                                RowLayout {
                                    Layout.alignment: bookStage.stacked ? Qt.AlignHCenter : Qt.AlignLeft
                                    spacing: 8

                                    Rectangle {
                                        color: Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b,
                                                       theme.light ? 0.16 : 0.22)
                                        border.color: Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b, 0.55)
                                        border.width: 1
                                        radius: Math.min(4, theme.radius)
                                        implicitWidth: audiobookTagLabel.implicitWidth + 16
                                        implicitHeight: 22

                                        Label {
                                            id: audiobookTagLabel
                                            anchors.centerIn: parent
                                            text: qsTr("Audiobook").toUpperCase()
                                            font.pixelSize: 10
                                            font.bold: true
                                            font.letterSpacing: 1.0
                                            color: win.activeAccent
                                        }
                                    }

                                    Label {
                                        visible: backend.currentGenre !== ""
                                        text: backend.currentGenre
                                        font.pixelSize: 11
                                        color: win.mutedColor
                                        elide: Text.ElideRight
                                    }
                                }

                                // Serif book title
                                Label {
                                    Layout.fillWidth: true
                                    text: backend.currentTitle
                                    font.family: "Serif"
                                    font.pixelSize: bookStage.stacked ? 22 : 28
                                    font.bold: true
                                    color: theme.foreground
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    horizontalAlignment: bookStage.stacked ? Text.AlignHCenter : Text.AlignLeft
                                }

                                // Author / Album line
                                Label {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: {
                                        const parts = []
                                        if (backend.currentArtist !== "")
                                            parts.push(backend.currentArtist)
                                        if (backend.currentAlbum !== "" && backend.currentAlbum !== backend.currentTitle)
                                            parts.push(backend.currentAlbum)
                                        return parts.join(" · ")
                                    }
                                    font.pixelSize: 14
                                    color: win.mutedColor
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    horizontalAlignment: bookStage.stacked ? Text.AlignHCenter : Text.AlignLeft
                                }

                                // Current chapter card
                                Rectangle {
                                    Layout.fillWidth: true
                                    visible: backend.chapterCount > 0 && backend.currentChapterTitle !== ""
                                    radius: Math.max(6, theme.radius + 2)
                                    color: theme.light
                                           ? Qt.rgba(0, 0, 0, 0.04)
                                           : Qt.rgba(255, 255, 255, 0.06)
                                    border.color: Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b,
                                                          theme.light ? 0.28 : 0.34)
                                    border.width: 1
                                    implicitHeight: chapterCardLayout.implicitHeight + 24

                                    ColumnLayout {
                                        id: chapterCardLayout
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Label {
                                                text: qsTr("Chapter %1 of %2")
                                                      .arg((backend.currentChapterIndex + 1).toLocaleString(Qt.locale(), 'f', 0))
                                                      .arg(backend.chapterCount.toLocaleString(Qt.locale(), 'f', 0))
                                                font.pixelSize: 11
                                                font.bold: true
                                                color: win.activeAccent
                                            }

                                            Item { Layout.fillWidth: true }

                                            Label {
                                                visible: win.chapterRemainingMs() > 0
                                                text: qsTr("%1 left").arg(win.formatTime(win.chapterRemainingMs()))
                                                font.pixelSize: 11
                                                color: win.mutedColor
                                            }
                                        }

                                        Label {
                                            Layout.fillWidth: true
                                            text: backend.currentChapterTitle
                                            font.pixelSize: 14
                                            font.bold: true
                                            color: theme.foreground
                                            elide: Text.ElideRight
                                        }

                                        // Chapter progress track
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 4
                                            radius: 2
                                            color: theme.light
                                                   ? Qt.rgba(0, 0, 0, 0.10)
                                                   : Qt.rgba(255, 255, 255, 0.14)

                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.top: parent.top
                                                anchors.bottom: parent.bottom
                                                width: parent.width * win.chapterProgress()
                                                radius: 2
                                                color: win.activeAccent
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            ToolButton {
                                                text: qsTr("Prev")
                                                font.pixelSize: 11
                                                implicitHeight: 26
                                                leftPadding: 10
                                                rightPadding: 10
                                                focusPolicy: Qt.NoFocus
                                                enabled: backend.currentChapterIndex > 0
                                                onClicked: backend.previousChapter()
                                            }

                                            ToolButton {
                                                text: qsTr("Next")
                                                font.pixelSize: 11
                                                implicitHeight: 26
                                                leftPadding: 10
                                                rightPadding: 10
                                                focusPolicy: Qt.NoFocus
                                                enabled: backend.currentChapterIndex + 1 < backend.chapterCount
                                                onClicked: backend.nextChapter()
                                            }

                                            Item { Layout.fillWidth: true }

                                            ToolButton {
                                                text: qsTr("View Chapters")
                                                font.pixelSize: 11
                                                implicitHeight: 26
                                                leftPadding: 10
                                                rightPadding: 10
                                                focusPolicy: Qt.NoFocus
                                                onClicked: {
                                                    win.drawerTab = 1
                                                    win.drawerOpen = true
                                                }
                                            }
                                        }
                                    }
                                }

                                // Overall book reading progress
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: backend.durationMs > 0
                                    spacing: 5

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 5
                                        radius: 2.5
                                        color: theme.light
                                               ? Qt.rgba(0, 0, 0, 0.10)
                                               : Qt.rgba(255, 255, 255, 0.12)

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: parent.width * Math.max(0, Math.min(1, backend.positionMs / backend.durationMs))
                                            radius: 2.5
                                            color: win.activeAccent
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true

                                        Label {
                                            readonly property int pct: Math.round(Math.max(0, Math.min(100, (backend.positionMs / backend.durationMs) * 100)))
                                            text: qsTr("%1% complete").arg(pct.toLocaleString(Qt.locale(), 'f', 0))
                                            font.pixelSize: 11
                                            font.bold: true
                                            color: win.activeAccent
                                        }

                                        Item { Layout.fillWidth: true }

                                        Label {
                                            text: qsTr("%1 left").arg(win.formatTime(Math.max(0, backend.durationMs - backend.positionMs)))
                                            font.pixelSize: 11
                                            color: win.mutedColor
                                        }
                                    }
                                }
                            }
                        }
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
                                    color: win.drawerTab === 0 ? win.activeAccent : win.mutedColor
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
                                        color: win.drawerTab === 0 ? win.activeAccent : "transparent"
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
                                    color: win.drawerTab === 1 ? win.activeAccent : win.mutedColor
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
                                        color: win.drawerTab === 1 ? win.activeAccent : "transparent"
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
                                            color: win.activeAccent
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
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                padding: 0
                                                focusPolicy: Qt.NoFocus
                                                icon.name: "list-remove"
                                                icon.width: 14
                                                icon.height: 14
                                                ToolTip.visible: hovered
                                                ToolTip.text: qsTr("Remove from queue")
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
                                                color: isCurrent ? win.activeAccent : theme.foreground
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
                                text: qsTr("Add Files…")
                                icon.name: "list-add"
                                icon.width: 14
                                icon.height: 14
                                display: AbstractButton.TextBesideIcon
                                font.pixelSize: 12
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.openFilesDialog()
                            }

                            ToolButton {
                                text: qsTr("Add Folder…")
                                icon.name: "folder-open"
                                icon.width: 14
                                icon.height: 14
                                display: AbstractButton.TextBesideIcon
                                font.pixelSize: 12
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.openFolderDialog()
                            }

                            Item { Layout.fillWidth: true }

                            ToolButton {
                                text: qsTr("Clear")
                                icon.name: "edit-clear-list"
                                icon.width: 14
                                icon.height: 14
                                display: AbstractButton.TextBesideIcon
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
                            Layout.preferredWidth: 230
                            spacing: 6

                            Button {
                                id: speedButton
                                objectName: "speedButton"
                                text: win.formatSpeed(backend.speed)
                                implicitHeight: 30
                                leftPadding: 10
                                rightPadding: 10
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.stepSpeed(1)
                                background: Rectangle {
                                    radius: Math.min(4, theme.radius)
                                    color: backend.speed !== 1.0 ? win.activeAccent : "transparent"
                                    border.color: backend.speed !== 1.0 ? win.activeAccent : win.borderColor
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: speedButton.text
                                    font.pixelSize: 12
                                    font.bold: backend.speed !== 1.0
                                    color: backend.speed !== 1.0 ? win.activeAccentForeground : theme.foreground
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
                                text: backend.sleepRemainingSeconds > 0
                                      ? win.formatTime(backend.sleepRemainingSeconds * 1000)
                                      : qsTr("Sleep")
                                implicitHeight: 30
                                leftPadding: 10
                                rightPadding: 10
                                focusPolicy: Qt.NoFocus
                                onClicked: backend.cycleSleepTimer()
                                background: Rectangle {
                                    radius: Math.min(4, theme.radius)
                                    color: backend.sleepRemainingSeconds > 0 ? win.activeAccent : "transparent"
                                    border.color: backend.sleepRemainingSeconds > 0 ? win.activeAccent : win.borderColor
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: sleepButton.text
                                    font.pixelSize: 12
                                    font.bold: backend.sleepRemainingSeconds > 0
                                    color: backend.sleepRemainingSeconds > 0 ? win.activeAccentForeground : win.mutedColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        Item { Layout.fillWidth: true }

                        // Center cluster: shuffle, previous, play/pause, next, repeat
                        RowLayout {
                            spacing: 6

                            ToolButton {
                                id: shuffleButton
                                objectName: "shuffleButton"
                                implicitWidth: 34
                                implicitHeight: 34
                                focusPolicy: Qt.NoFocus
                                icon.name: "media-playlist-shuffle"
                                icon.width: 16
                                icon.height: 16
                                icon.color: backend.shuffle ? win.activeAccent : win.mutedColor
                                ToolTip.visible: hovered
                                ToolTip.text: backend.shuffle ? qsTr("Disable shuffle") : qsTr("Shuffle")
                                onClicked: backend.toggleShuffle()
                            }

                            ToolButton {
                                objectName: "prevButton"
                                implicitWidth: 36
                                implicitHeight: 36
                                focusPolicy: Qt.NoFocus
                                enabled: backend.hasTrack
                                icon.name: "media-skip-backward"
                                icon.width: 18
                                icon.height: 18
                                icon.color: theme.foreground
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Previous track")
                                onClicked: backend.previousTrack()
                            }

                            // Primary circular Play/Pause button
                            Rectangle {
                                id: playButton
                                objectName: "playButton"
                                Layout.preferredWidth: 48
                                Layout.preferredHeight: 48
                                radius: 24
                                color: win.activeAccent
                                opacity: backend.hasTrack ? 1.0 : 0.5
                                Accessible.role: Accessible.Button
                                Accessible.name: backend.playing ? qsTr("Pause") : qsTr("Play")

                                Canvas {
                                    id: playGlyph
                                    anchors.centerIn: parent
                                    width: 22
                                    height: 22
                                    property bool isPlaying: backend.playing
                                    property color fg: win.activeAccentForeground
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
                                implicitWidth: 36
                                implicitHeight: 36
                                focusPolicy: Qt.NoFocus
                                enabled: backend.hasTrack
                                icon.name: "media-skip-forward"
                                icon.width: 18
                                icon.height: 18
                                icon.color: theme.foreground
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Next track")
                                onClicked: backend.nextTrack()
                            }

                            ToolButton {
                                id: repeatButton
                                objectName: "repeatButton"
                                implicitWidth: 34
                                implicitHeight: 34
                                focusPolicy: Qt.NoFocus
                                icon.name: backend.repeatMode === 2
                                           ? "media-playlist-repeat-song"
                                           : "media-playlist-repeat"
                                icon.width: 16
                                icon.height: 16
                                icon.color: backend.repeatMode > 0 ? win.activeAccent : win.mutedColor
                                ToolTip.visible: hovered
                                ToolTip.text: backend.repeatMode === 2
                                              ? qsTr("Repeat current track")
                                              : backend.repeatMode === 1
                                                ? qsTr("Repeat queue")
                                                : qsTr("Repeat off")
                                onClicked: backend.cycleRepeat()
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Right cluster: mute, volume slider, and Elisa-style playlist toggle
                        RowLayout {
                            Layout.preferredWidth: 230
                            spacing: 6

                            Item { Layout.fillWidth: true }

                            ToolButton {
                                id: muteButton
                                objectName: "muteButton"
                                implicitWidth: 32
                                implicitHeight: 30
                                focusPolicy: Qt.NoFocus
                                icon.name: backend.muted || backend.volume <= 0.001
                                           ? "audio-volume-muted"
                                           : backend.volume < 0.34
                                             ? "audio-volume-low"
                                             : backend.volume < 0.67
                                               ? "audio-volume-medium"
                                               : "audio-volume-high"
                                icon.width: 16
                                icon.height: 16
                                icon.color: backend.muted ? win.activeAccent : win.mutedColor
                                ToolTip.visible: hovered
                                ToolTip.text: backend.muted || backend.volume <= 0.001
                                              ? qsTr("Unmute")
                                              : qsTr("Mute")
                                onClicked: backend.toggleMute()
                            }

                            Slider {
                                id: volumeSlider
                                objectName: "volumeSlider"
                                Layout.preferredWidth: 104
                                from: 0
                                to: 1
                                value: backend.muted ? 0 : backend.volume
                                focusPolicy: Qt.NoFocus
                                onMoved: backend.setVolume(value)
                            }

                            ToolButton {
                                objectName: "queueToggleButton"
                                implicitWidth: 32
                                implicitHeight: 30
                                focusPolicy: Qt.NoFocus
                                icon.name: "view-media-playlist"
                                icon.width: 16
                                icon.height: 16
                                icon.color: win.drawerOpen ? win.activeAccent : win.mutedColor
                                ToolTip.visible: hovered
                                ToolTip.text: win.drawerOpen ? qsTr("Hide queue") : qsTr("Show queue")
                                onClicked: win.drawerOpen = !win.drawerOpen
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
            color: Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b, 0.12)
            border.width: 2
            border.color: win.activeAccent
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

    // Native KDE Keyboard Shortcuts dialog
    Dialog {
        id: help
        objectName: "help"
        title: qsTr("Keyboard shortcuts")
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        standardButtons: Dialog.Close

        GridLayout {
            columns: 2
            columnSpacing: 28
            rowSpacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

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
                    { keys: "B", action: qsTr("Toggle bookshelf") },
                    { keys: "L / C", action: qsTr("Toggle queue or chapters") },
                    { keys: "R / S", action: qsTr("Cycle repeat or toggle shuffle") },
                    { keys: "T", action: qsTr("Cycle sleep timer") },
                    { keys: "Ctrl + ,", action: qsTr("Open settings") },
                    { keys: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Q", action: qsTr("Quit") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 12

                    Label {
                        Layout.preferredWidth: 100
                        text: modelData.keys
                        color: win.activeAccent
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

    // Modern Plasma 6 FormCard-style Configure dialog
    Dialog {
        id: settingsDialog
        objectName: "settingsDialog"
        title: qsTr("Configure")
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        standardButtons: Dialog.Close
        padding: 0
        width: Math.min(600, win.width - 48)
        height: Math.min(540, win.height - 64)

        readonly property color cardColor: theme.light
            ? "#ffffff"
            : Qt.lighter(theme.background, 1.32)
        readonly property color cardBorder: theme.light
            ? Qt.rgba(0, 0, 0, 0.10)
            : Qt.rgba(255, 255, 255, 0.10)
        readonly property color dividerColor: theme.light
            ? Qt.rgba(0, 0, 0, 0.07)
            : Qt.rgba(255, 255, 255, 0.08)

        ScrollView {
            id: settingsScroll
            anchors.fill: parent
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ColumnLayout {
                width: settingsScroll.availableWidth
                spacing: 16

                Item { Layout.preferredHeight: 2 }

                // General card
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 6

                    Label {
                        text: qsTr("General:")
                        font.bold: true
                        font.pixelSize: 13
                        color: win.mutedColor
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: 10
                        color: settingsDialog.cardColor
                        border.color: settingsDialog.cardBorder
                        border.width: 1
                        implicitHeight: generalCardCol.implicitHeight

                        ColumnLayout {
                            id: generalCardCol
                            width: parent.width
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 14

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Remember playback position")
                                        color: theme.foreground
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: qsTr("Resume audiobooks and tracks where you left off.")
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                    }
                                }

                                Switch {
                                    id: rememberPositionCheck
                                    objectName: "rememberPositionCheck"
                                    onToggled: backend.setRememberPosition(checked)
                                    Binding {
                                        target: rememberPositionCheck
                                        property: "checked"
                                        value: backend.rememberPosition
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                color: settingsDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 14

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Player layout:")
                                        color: theme.foreground
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: qsTr("Automatically switches from spinning vinyl to book mode for audiobooks.")
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                    }
                                }

                                ComboBox {
                                    id: layoutModeCombo
                                    objectName: "layoutModeCombo"
                                    Layout.minimumWidth: 210
                                    implicitContentWidthPolicy: ComboBox.WidestText
                                    textRole: "text"
                                    valueRole: "value"
                                    model: [
                                        { text: qsTr("Automatic (detect audiobooks)"), value: 0 },
                                        { text: qsTr("Always vinyl"), value: 1 },
                                        { text: qsTr("Always book"), value: 2 }
                                    ]
                                    delegate: ItemDelegate {
                                        required property var modelData
                                        required property int index
                                        width: ListView.view ? ListView.view.width : implicitWidth
                                        implicitHeight: Math.max(30, implicitContentHeight + 10)
                                        leftPadding: 10
                                        rightPadding: 10
                                        text: modelData.text
                                        font: layoutModeCombo.font
                                        highlighted: layoutModeCombo.highlightedIndex === index
                                        hoverEnabled: layoutModeCombo.hoverEnabled
                                    }
                                    onActivated: backend.setLayoutMode(currentValue)
                                    Binding {
                                        target: layoutModeCombo
                                        property: "currentIndex"
                                        value: backend.layoutMode
                                    }
                                }
                            }
                        }
                    }
                }

                // Playback card
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 6

                    Label {
                        text: qsTr("Controls")
                        font.bold: true
                        font.pixelSize: 13
                        color: win.mutedColor
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: 10
                        color: settingsDialog.cardColor
                        border.color: settingsDialog.cardBorder
                        border.width: 1
                        implicitHeight: playbackCardCol.implicitHeight

                        ColumnLayout {
                            id: playbackCardCol
                            width: parent.width
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 8

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Playback speed:")
                                    color: theme.foreground
                                }

                                ToolButton {
                                    icon.name: "list-remove"
                                    icon.width: 14
                                    icon.height: 14
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Decrease playback speed")
                                    onClicked: backend.stepSpeed(-1)
                                }

                                Label {
                                    Layout.preferredWidth: 46
                                    horizontalAlignment: Text.AlignHCenter
                                    text: win.formatSpeed(backend.speed)
                                    font.bold: true
                                    color: theme.foreground
                                }

                                ToolButton {
                                    icon.name: "list-add"
                                    icon.width: 14
                                    icon.height: 14
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Increase playback speed")
                                    onClicked: backend.stepSpeed(1)
                                }

                                Button {
                                    text: qsTr("Reset Speed")
                                    onClicked: backend.resetSpeed()
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                color: settingsDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 14

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Repeat:")
                                    color: theme.foreground
                                }

                                ComboBox {
                                    id: repeatModeCombo
                                    Layout.minimumWidth: 165
                                    implicitContentWidthPolicy: ComboBox.WidestText
                                    textRole: "text"
                                    valueRole: "value"
                                    model: [
                                        { text: qsTr("Off"), value: 0 },
                                        { text: qsTr("All tracks"), value: 1 },
                                        { text: qsTr("Current track"), value: 2 }
                                    ]
                                    delegate: ItemDelegate {
                                        required property var modelData
                                        required property int index
                                        width: ListView.view ? ListView.view.width : implicitWidth
                                        implicitHeight: Math.max(30, implicitContentHeight + 10)
                                        leftPadding: 10
                                        rightPadding: 10
                                        text: modelData.text
                                        font: repeatModeCombo.font
                                        highlighted: repeatModeCombo.highlightedIndex === index
                                        hoverEnabled: repeatModeCombo.hoverEnabled
                                    }
                                    onActivated: {
                                        let guard = 0
                                        while (backend.repeatMode !== currentValue && guard++ < 3)
                                            backend.cycleRepeat()
                                    }
                                    Binding {
                                        target: repeatModeCombo
                                        property: "currentIndex"
                                        value: backend.repeatMode
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                color: settingsDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 14

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Shuffle:")
                                        color: theme.foreground
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: qsTr("Play tracks in random order")
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                    }
                                }

                                Switch {
                                    id: shuffleCheck
                                    onToggled: backend.toggleShuffle()
                                    Binding {
                                        target: shuffleCheck
                                        property: "checked"
                                        value: backend.shuffle
                                    }
                                }
                            }
                        }
                    }
                }

                // Appearance card
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 6

                    Label {
                        text: qsTr("Appearance:")
                        font.bold: true
                        font.pixelSize: 13
                        color: win.mutedColor
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: 10
                        color: settingsDialog.cardColor
                        border.color: settingsDialog.cardBorder
                        border.width: 1
                        implicitHeight: appearanceCardCol.implicitHeight

                        ColumnLayout {
                            id: appearanceCardCol
                            width: parent.width
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 14

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Label {
                                        Layout.fillWidth: true
                                        text: qsTr("Match colors to audiobook cover")
                                        color: theme.foreground
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: qsTr("Tint player accents and backdrop from the book cover artwork.")
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                    }
                                }

                                Switch {
                                    id: matchCoverColorsCheck
                                    objectName: "matchCoverColorsCheck"
                                    onToggled: backend.setMatchCoverColors(checked)
                                    Binding {
                                        target: matchCoverColorsCheck
                                        property: "checked"
                                        value: backend.matchCoverColors
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                color: settingsDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 12

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Theme:")
                                    color: theme.foreground
                                }

                                Rectangle {
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: theme.accent
                                    border.color: settingsDialog.cardBorder
                                    border.width: 1
                                }

                                Label {
                                    text: theme.light ? qsTr("Light") : qsTr("Dark")
                                    color: win.mutedColor
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                color: settingsDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 12

                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Language:")
                                    color: theme.foreground
                                }

                                Label {
                                    text: translator.language
                                    color: win.mutedColor
                                }
                            }
                        }
                    }
                }

                Item { Layout.preferredHeight: 12 }
            }
        }
    }

    // Modern Plasma 6 FormCard.AboutPage-style About dialog
    Dialog {
        id: aboutDialog
        objectName: "aboutDialog"
        title: qsTr("About Spin")
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        standardButtons: Dialog.Close
        padding: 0
        width: Math.min(500, win.width - 48)
        height: Math.min(500, win.height - 64)

        readonly property color cardColor: theme.light
            ? "#ffffff"
            : Qt.lighter(theme.background, 1.32)
        readonly property color cardBorder: theme.light
            ? Qt.rgba(0, 0, 0, 0.10)
            : Qt.rgba(255, 255, 255, 0.10)
        readonly property color dividerColor: theme.light
            ? Qt.rgba(0, 0, 0, 0.07)
            : Qt.rgba(255, 255, 255, 0.08)

        ScrollView {
            id: aboutScroll
            anchors.fill: parent
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            ColumnLayout {
                width: aboutScroll.availableWidth
                spacing: 16

                Item { Layout.preferredHeight: 2 }

                // Hero identity card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    radius: 10
                    color: aboutDialog.cardColor
                    border.color: aboutDialog.cardBorder
                    border.width: 1
                    implicitHeight: heroCol.implicitHeight + 32

                    RowLayout {
                        id: heroCol
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 16

                        Image {
                            source: "qrc:/spin.svg"
                            sourceSize.width: 64
                            sourceSize.height: 64
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 64
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLayout {
                                spacing: 8

                                Label {
                                    text: "Spin"
                                    font.pixelSize: 22
                                    font.bold: true
                                    color: theme.foreground
                                }

                                Rectangle {
                                    radius: 10
                                    color: Qt.rgba(win.activeAccent.r, win.activeAccent.g, win.activeAccent.b,
                                                   theme.light ? 0.16 : 0.24)
                                    implicitWidth: verLabel.implicitWidth + 14
                                    implicitHeight: 20

                                    Label {
                                        id: verLabel
                                        anchors.centerIn: parent
                                        text: qsTr("Version %1").arg(Qt.application.version)
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: win.activeAccent
                                    }
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: qsTr("Play audiobooks and music with a spinning vinyl disc or hardcover book layout.")
                                font.pixelSize: 13
                                color: win.mutedColor
                            }
                        }
                    }
                }

                // Details card
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 6

                    Label {
                        text: qsTr("About")
                        font.bold: true
                        font.pixelSize: 13
                        color: win.mutedColor
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: 10
                        color: aboutDialog.cardColor
                        border.color: aboutDialog.cardBorder
                        border.width: 1
                        implicitHeight: aboutDetailsCol.implicitHeight

                        ColumnLayout {
                            id: aboutDetailsCol
                            width: parent.width
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Desktop:")
                                    color: theme.foreground
                                }
                                Label {
                                    text: "KDE Plasma"
                                    color: win.mutedColor
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                color: aboutDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("Interface:")
                                    color: theme.foreground
                                }
                                Label {
                                    text: "Qt Quick & qqc2-desktop-style"
                                    color: win.mutedColor
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                color: aboutDialog.dividerColor
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                Label {
                                    Layout.fillWidth: true
                                    text: qsTr("License:")
                                    color: theme.foreground
                                }
                                Label {
                                    text: "LGPL-3.0-or-later"
                                    color: win.mutedColor
                                }
                            }
                        }
                    }
                }

                // Libraries card
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 6

                    Label {
                        text: qsTr("Libraries")
                        font.bold: true
                        font.pixelSize: 13
                        color: win.mutedColor
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: 10
                        color: aboutDialog.cardColor
                        border.color: aboutDialog.cardBorder
                        border.width: 1
                        implicitHeight: libsCardCol.implicitHeight

                        ColumnLayout {
                            id: libsCardCol
                            width: parent.width
                            spacing: 0

                            Label {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                wrapMode: Text.WordWrap
                                text: "Qt 6 (Core, Gui, Widgets, Qml, Quick, QuickControls2, Multimedia, DBus, Network)"
                                font.pixelSize: 12
                                color: theme.foreground
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                color: aboutDialog.dividerColor
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                text: "FFmpeg / ffprobe"
                                font.pixelSize: 12
                                color: theme.foreground
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                color: aboutDialog.dividerColor
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                text: "KDE Desktop Style (qqc2-desktop-style)"
                                font.pixelSize: 12
                                color: theme.foreground
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                color: aboutDialog.dividerColor
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.margins: 12
                                text: "xdg-desktop-portal"
                                font.pixelSize: 12
                                color: theme.foreground
                            }
                        }
                    }
                }

                // License card
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 6

                    Label {
                        text: qsTr("License")
                        font.bold: true
                        font.pixelSize: 13
                        color: win.mutedColor
                        Layout.leftMargin: 4
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: 10
                        color: aboutDialog.cardColor
                        border.color: aboutDialog.cardBorder
                        border.width: 1
                        implicitHeight: licenseText.implicitHeight + 24

                        Label {
                            id: licenseText
                            anchors.fill: parent
                            anchors.margins: 12
                            wrapMode: Text.WordWrap
                            font.pixelSize: 11
                            color: win.mutedColor
                            text: "GNU Lesser General Public License v3.0 or later (LGPL-3.0-or-later)\n\nCopyright (c) 2026 Dhanush-Proj\n\nThis program is free software: you can redistribute it and/or modify it under the terms of the GNU Lesser General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.\n\nThis program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See <https://www.gnu.org/licenses/>.\n\nUpstream starter templates originally copyright (c) David Heinemeier Hansson under the MIT License."
                        }
                    }
                }

                Item { Layout.preferredHeight: 12 }
            }
        }
    }
}
