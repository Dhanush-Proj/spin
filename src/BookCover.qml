import QtQuick

Item {
    id: root

    property bool playing: false
    property real progress: 0.0
    property string coverUrl: ""
    property string title: ""
    property string artist: ""
    property color accentColor: "#3daee9"
    property color accentForeground: "#000000"
    property bool lightTheme: false

    signal clicked()

    implicitWidth: 260
    implicitHeight: 340

    // Keep physical book geometry (spine on the left, pages on the right)
    // consistent in RTL locales, matching VinylDisc.qml.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    readonly property bool hasCover: coverImage.status === Image.Ready
    readonly property real rawRatio: (hasCover && coverImage.sourceSize.width > 0)
        ? coverImage.sourceSize.height / coverImage.sourceSize.width
        : 1.12
    // Clamp so portrait novels keep their tall proportion and square covers stay square.
    readonly property real coverRatio: Math.max(0.95, Math.min(1.50, rawRatio))

    readonly property real pageDepth: Math.max(10, Math.round(width * 0.052))
    readonly property real bottomMargin: 28
    readonly property real maxBookH: Math.max(180, height - bottomMargin - 12)
    readonly property real maxBookW: Math.max(140, width - pageDepth - 24)
    readonly property real bookH: Math.min(maxBookH, maxBookW * coverRatio)
    readonly property real bookW: Math.min(maxBookW, bookH / coverRatio)
    readonly property real bookX: (width - (bookW + pageDepth)) / 2
    readonly property real bookY: (height - bottomMargin - bookH) / 2 + 4
    readonly property real spineW: Math.max(12, Math.round(bookW * 0.068))
    readonly property real cornerR: 3
    readonly property real clampedProgress: Math.max(0, Math.min(1, root.progress))

    // Ambient tinted drop shadow beneath the book
    Rectangle {
        x: root.bookX + 8
        y: root.bookY + 14
        width: root.bookW + root.pageDepth - 2
        height: root.bookH + 6
        radius: 6
        color: root.lightTheme
               ? Qt.rgba(0, 0, 0, 0.22)
               : Qt.rgba(0, 0, 0, 0.55)
    }

    Rectangle {
        x: root.bookX + 2
        y: root.bookY + 8
        width: root.bookW + root.pageDepth + 4
        height: root.bookH + 2
        radius: 4
        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b,
                       root.lightTheme ? 0.14 : 0.22)
    }

    // Bookmark ribbon peeking beneath the bottom edge
    Item {
        id: ribbonGroup
        readonly property real ribbonW: Math.max(12, Math.round(root.bookW * 0.065))
        readonly property real dropBase: root.playing ? 22 : 14
        readonly property real dropExtra: root.clampedProgress * 8

        x: root.bookX + root.bookW * 0.72
        y: root.bookY + root.bookH - 8
        width: ribbonW
        height: dropBase + dropExtra

        Behavior on height {
            NumberAnimation {
                duration: 460
                easing.type: Easing.OutCubic
            }
        }

        Canvas {
            id: ribbonCanvas
            anchors.fill: parent
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Connections {
                target: root
                function onAccentColorChanged() { ribbonCanvas.requestPaint() }
                function onPlayingChanged() { ribbonCanvas.requestPaint() }
            }
            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                const notch = Math.min(8, h * 0.35)
                ctx.clearRect(0, 0, w, h)
                ctx.beginPath()
                ctx.moveTo(0, 0)
                ctx.lineTo(w, 0)
                ctx.lineTo(w, h)
                ctx.lineTo(w / 2, h - notch)
                ctx.lineTo(0, h)
                ctx.closePath()
                ctx.fillStyle = root.accentColor.toString()
                ctx.fill()

                ctx.fillStyle = "rgba(0,0,0,0.16)"
                ctx.fillRect(0, 0, w * 0.22, h)
                ctx.fillStyle = "rgba(255,255,255,0.14)"
                ctx.fillRect(w * 0.56, 0, w * 0.14, h - notch * 0.4)
            }
        }
    }

    // Back hardcover board slightly offset behind the page block
    Rectangle {
        x: root.bookX + 2
        y: root.bookY + 2
        width: root.bookW + root.pageDepth
        height: root.bookH
        radius: root.cornerR
        color: Qt.darker(root.accentColor, 2.2)
    }

    // Stacked parchment page edges along the right edge
    Canvas {
        id: pagesCanvas
        x: root.bookX + root.bookW - 4
        y: root.bookY + 5
        width: root.pageDepth + 4
        height: root.bookH - 10
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
            target: root
            function onLightThemeChanged() { pagesCanvas.requestPaint() }
        }
        onPaint: {
            const ctx = getContext("2d")
            const w = width
            const h = height
            ctx.clearRect(0, 0, w, h)

            const paperGrad = ctx.createLinearGradient(0, 0, w, 0)
            paperGrad.addColorStop(0, root.lightTheme ? "#d8d1c2" : "#bfb6a4")
            paperGrad.addColorStop(0.55, root.lightTheme ? "#f2ece0" : "#e8dfd0")
            paperGrad.addColorStop(1, root.lightTheme ? "#dfd7c7" : "#cfc5b2")

            ctx.fillStyle = paperGrad
            ctx.fillRect(0, 0, w - 1, h)

            const lines = Math.max(4, Math.floor((w - 2) / 2.6))
            ctx.lineWidth = 0.75
            for (let i = 1; i < lines; ++i) {
                const lx = (w - 2) * (i / lines)
                ctx.strokeStyle = i % 2 === 0
                    ? "rgba(80,68,50,0.22)"
                    : "rgba(255,255,255,0.28)"
                ctx.beginPath()
                ctx.moveTo(lx, 1)
                ctx.lineTo(lx, h - 1)
                ctx.stroke()
            }

            const shadowGrad = ctx.createLinearGradient(0, 0, 6, 0)
            shadowGrad.addColorStop(0, "rgba(0,0,0,0.38)")
            shadowGrad.addColorStop(1, "rgba(0,0,0,0.0)")
            ctx.fillStyle = shadowGrad
            ctx.fillRect(0, 0, 6, h)
        }
    }

    // Front hardcover board with direct Image rendering (no MultiEffect mask bugs)
    Item {
        id: frontBoard
        x: root.bookX
        y: root.bookY
        width: root.bookW
        height: root.bookH

        // Solid backing behind cover art while decoding
        Rectangle {
            anchors.fill: parent
            radius: root.cornerR
            color: Qt.darker(root.accentColor, 1.5)
            visible: root.hasCover
        }

        // Direct QML Image works reliably across OpenGL, Vulkan, Software, and Offscreen
        Image {
            id: coverImage
            objectName: "bookCoverImage"
            anchors.fill: parent
            source: root.coverUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            smooth: true
            mipmap: true
            cache: true
            visible: root.hasCover
        }

        // Fallback clothbound hardcover when no cover image is available
        Canvas {
            id: fallbackCanvas
            anchors.fill: parent
            visible: !root.hasCover
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Connections {
                target: root
                function onAccentColorChanged() { fallbackCanvas.requestPaint() }
                function onAccentForegroundChanged() { fallbackCanvas.requestPaint() }
                function onTitleChanged() { fallbackCanvas.requestPaint() }
                function onArtistChanged() { fallbackCanvas.requestPaint() }
                function onLightThemeChanged() { fallbackCanvas.requestPaint() }
            }
            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                ctx.clearRect(0, 0, w, h)

                const clothGrad = ctx.createLinearGradient(0, 0, w, h)
                clothGrad.addColorStop(0, Qt.lighter(root.accentColor, 1.12).toString())
                clothGrad.addColorStop(0.55, root.accentColor.toString())
                clothGrad.addColorStop(1, Qt.darker(root.accentColor, 1.42).toString())
                ctx.fillStyle = clothGrad
                ctx.fillRect(0, 0, w, h)

                ctx.strokeStyle = "rgba(255,255,255,0.06)"
                ctx.lineWidth = 1
                for (let y = 0; y < h; y += 5) {
                    ctx.beginPath()
                    ctx.moveTo(0, y)
                    ctx.lineTo(w, y)
                    ctx.stroke()
                }

                const pad = Math.max(16, w * 0.11)
                const fx = root.spineW + pad * 0.65
                const fw = w - fx - pad * 0.75
                ctx.strokeStyle = root.accentForeground.toString()
                ctx.globalAlpha = 0.38
                ctx.lineWidth = 1.4
                ctx.strokeRect(fx, pad, fw, h - pad * 2)
                ctx.globalAlpha = 0.18
                ctx.strokeRect(fx + 5, pad + 5, fw - 10, h - pad * 2 - 10)

                const centerX = fx + fw / 2
                ctx.fillStyle = root.accentForeground.toString()
                ctx.globalAlpha = 0.55
                ctx.fillRect(centerX - 18, h * 0.30, 36, 1.5)
                ctx.fillRect(centerX - 18, h * 0.72, 36, 1.5)

                ctx.globalAlpha = 0.92
                ctx.textAlign = "center"
                ctx.textBaseline = "middle"
                const titleFontSize = Math.max(13, Math.round(w * 0.082))
                ctx.font = "bold " + titleFontSize + "px serif"
                const displayTitle = root.title.length > 0 ? root.title : "Audiobook"
                const words = displayTitle.split(" ")
                const lines = []
                let current = ""
                const maxLineW = fw - 20
                for (let i = 0; i < words.length; ++i) {
                    const test = current === "" ? words[i] : current + " " + words[i]
                    if (ctx.measureText(test).width > maxLineW && current !== "") {
                        lines.push(current)
                        current = words[i]
                        if (lines.length === 3)
                            break
                    } else {
                        current = test
                    }
                }
                if (current !== "" && lines.length < 4)
                    lines.push(current)

                const lineH = titleFontSize * 1.25
                const startY = h * 0.49 - ((lines.length - 1) * lineH) / 2
                for (let j = 0; j < lines.length; ++j)
                    ctx.fillText(lines[j], centerX, startY + j * lineH)

                if (root.artist !== "") {
                    ctx.globalAlpha = 0.72
                    ctx.font = Math.max(10, Math.round(w * 0.048)) + "px sans-serif"
                    ctx.fillText(root.artist, centerX, h * 0.80, maxLineW)
                }
            }
        }

        // Spine crease lighting, subtle diagonal sheen, and outer hardcover rim
        Canvas {
            id: overlayCanvas
            anchors.fill: parent
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Connections {
                target: root
                function onLightThemeChanged() { overlayCanvas.requestPaint() }
            }
            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                ctx.clearRect(0, 0, w, h)

                const spineGrad = ctx.createLinearGradient(0, 0, root.spineW + 10, 0)
                spineGrad.addColorStop(0.0, "rgba(0,0,0,0.40)")
                spineGrad.addColorStop(0.28, "rgba(255,255,255,0.14)")
                spineGrad.addColorStop(0.55, "rgba(0,0,0,0.34)")
                spineGrad.addColorStop(0.68, "rgba(255,255,255,0.16)")
                spineGrad.addColorStop(1.0, "rgba(0,0,0,0.0)")
                ctx.fillStyle = spineGrad
                ctx.fillRect(0, 0, root.spineW + 10, h)

                const sheenGrad = ctx.createLinearGradient(0, 0, w * 0.85, h * 0.55)
                sheenGrad.addColorStop(0.0, "rgba(255,255,255,0.14)")
                sheenGrad.addColorStop(0.32, "rgba(255,255,255,0.02)")
                sheenGrad.addColorStop(1.0, "rgba(255,255,255,0.0)")
                ctx.fillStyle = sheenGrad
                ctx.fillRect(0, 0, w, h)

                ctx.strokeStyle = root.lightTheme ? "rgba(0,0,0,0.18)" : "rgba(255,255,255,0.16)"
                ctx.lineWidth = 1
                ctx.strokeRect(0.5, 0.5, w - 1, h - 1)
            }
        }

        // Small ribbon fold cap tucked over the top edge of the book cover
        Rectangle {
            x: root.bookW * 0.72
            y: -2
            width: Math.max(12, Math.round(root.bookW * 0.065))
            height: 6
            radius: 1
            color: root.accentColor
            opacity: 0.92
        }
    }

    // Subtle reading-progress bar tucked into the front cover's bottom lip
    Rectangle {
        visible: root.clampedProgress > 0
        x: root.bookX + root.spineW
        y: root.bookY + root.bookH - 3
        width: (root.bookW - root.spineW - 4) * root.clampedProgress
        height: 3
        radius: 1.5
        color: root.accentColor
        opacity: 0.95
    }

    // Click anywhere on the book to play/pause
    MouseArea {
        x: root.bookX
        y: root.bookY
        width: root.bookW + root.pageDepth
        height: root.bookH
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
