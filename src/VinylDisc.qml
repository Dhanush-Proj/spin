import QtQuick

Item {
    id: root

    property bool spinning: false
    property bool hasTrack: false
    property real progress: 0.0
    property string coverUrl: ""
    property string title: ""
    property string artist: ""
    property color accentColor: "#FFD60A"
    property color accentForeground: "#000000"
    property bool lightTheme: false
    property color surfaceColor: "#18181b"

    signal clicked()

    implicitWidth: 340
    implicitHeight: 300

    // Keep turntable geometry left-to-right even in RTL locales so the tonearm
    // stays in its natural resting position on the right side.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    readonly property real discSize: Math.max(160, Math.min(height - 16, width - 84, 340))
    readonly property real labelSize: discSize * 0.39
    readonly property real discCenterX: (width - discSize * 0.16) / 2
    readonly property real discCenterY: height / 2

    // Outer turntable platter base ring
    Rectangle {
        id: platter
        width: root.discSize + 18
        height: width
        x: root.discCenterX - width / 2
        y: root.discCenterY - height / 2
        radius: width / 2
        color: root.lightTheme ? Qt.rgba(0, 0, 0, 0.07) : Qt.rgba(255, 255, 255, 0.05)
        border.width: 1
        border.color: root.lightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(255, 255, 255, 0.10)
    }

    // Rotating vinyl record
    Item {
        id: disc
        objectName: "vinylDisc"
        width: root.discSize
        height: root.discSize
        x: root.discCenterX - width / 2
        y: root.discCenterY - height / 2

        RotationAnimation on rotation {
            from: 0
            to: 360
            // Calm, hypnotic spin speed (20 RPM visual cadence) that stays readable.
            duration: 3000
            loops: Animation.Infinite
            // Keep running and toggle paused so pausing preserves the angle
            // and never triggers setPaused() warnings on a stopped animation.
            running: true
            paused: !root.spinning
        }

        Canvas {
            id: grooveCanvas
            anchors.fill: parent
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                const cx = w / 2
                const cy = h / 2
                const r = w / 2 - 1

                ctx.clearRect(0, 0, w, h)

                // Base vinyl body
                const baseGrad = ctx.createRadialGradient(cx, cy, r * 0.35, cx, cy, r)
                baseGrad.addColorStop(0, "#1d1d21")
                baseGrad.addColorStop(0.75, "#111114")
                baseGrad.addColorStop(1, "#0b0b0d")
                ctx.beginPath()
                ctx.arc(cx, cy, r, 0, Math.PI * 2)
                ctx.fillStyle = baseGrad
                ctx.fill()

                // Outer bevel rim
                ctx.beginPath()
                ctx.arc(cx, cy, r - 1, 0, Math.PI * 2)
                ctx.strokeStyle = "rgba(255,255,255,0.14)"
                ctx.lineWidth = 1.5
                ctx.stroke()

                // Concentric micro-grooves with subtle album track band dividers
                const innerR = r * 0.42
                const outerR = r * 0.965
                for (let gr = innerR; gr <= outerR; gr += 2.6) {
                    const norm = (gr - innerR) / (outerR - innerR)
                    const isTrackGap = Math.abs(norm - 0.24) < 0.012
                                       || Math.abs(norm - 0.51) < 0.012
                                       || Math.abs(norm - 0.77) < 0.012
                    ctx.beginPath()
                    ctx.arc(cx, cy, gr, 0, Math.PI * 2)
                    if (isTrackGap) {
                        ctx.strokeStyle = "rgba(0,0,0,0.65)"
                        ctx.lineWidth = 2.0
                    } else {
                        const alpha = 0.045 + (Math.sin(gr * 1.15) * 0.5 + 0.5) * 0.045
                        ctx.strokeStyle = "rgba(255,255,255," + alpha.toFixed(3) + ")"
                        ctx.lineWidth = 0.75
                    }
                    ctx.stroke()
                }

                // Subtle rotating sheen ticks so spin is unmistakably visible
                // even before looking at the center label.
                ctx.save()
                ctx.translate(cx, cy)
                for (let i = 0; i < 2; ++i) {
                    ctx.rotate(Math.PI)
                    ctx.beginPath()
                    ctx.arc(0, 0, outerR * 0.86, -0.18, 0.18)
                    ctx.strokeStyle = "rgba(255,255,255,0.09)"
                    ctx.lineWidth = 1.2
                    ctx.stroke()
                }
                ctx.restore()
            }
        }

        // Center record label (rotates with the disc)
        Rectangle {
            id: labelBg
            anchors.centerIn: parent
            width: root.labelSize
            height: root.labelSize
            radius: width / 2
            color: root.hasTrack ? root.accentColor : (root.lightTheme ? "#d4d4d8" : "#27272a")
            border.width: 2
            border.color: "#0b0b0d"

            // Fallback label artwork when there is no cover image
            Canvas {
                id: labelArt
                anchors.fill: parent
                visible: !coverCanvas.imageReady
                antialiasing: true

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                Connections {
                    target: root
                    function onAccentForegroundChanged() { labelArt.requestPaint() }
                    function onHasTrackChanged() { labelArt.requestPaint() }
                    function onTitleChanged() { labelArt.requestPaint() }
                    function onLightThemeChanged() { labelArt.requestPaint() }
                }

                onPaint: {
                    const ctx = getContext("2d")
                    const w = width
                    const h = height
                    const cx = w / 2
                    const cy = h / 2
                    const r = w / 2 - 2
                    ctx.clearRect(0, 0, w, h)

                    const fg = root.hasTrack
                               ? root.accentForeground
                               : (root.lightTheme ? "#3f3f46" : "#a1a1aa")

                    // Subtle concentric print rings on the paper label
                    ctx.strokeStyle = fg
                    ctx.globalAlpha = 0.28
                    ctx.lineWidth = 1
                    ctx.beginPath()
                    ctx.arc(cx, cy, r * 0.86, 0, Math.PI * 2)
                    ctx.stroke()

                    ctx.globalAlpha = 0.55
                    ctx.lineWidth = 2.5
                    ctx.beginPath()
                    ctx.arc(cx, cy, r * 0.72, -0.55, 0.55)
                    ctx.stroke()

                    ctx.beginPath()
                    ctx.arc(cx, cy, r * 0.72, Math.PI - 0.55, Math.PI + 0.55)
                    ctx.stroke()

                    // Side marker line so spin direction and speed read clearly
                    ctx.globalAlpha = 0.9
                    ctx.fillStyle = fg
                    ctx.font = "bold " + Math.max(8, Math.round(r * 0.17)) + "px sans-serif"
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillText("SPIN", cx, cy - r * 0.42)

                    ctx.globalAlpha = 0.65
                    ctx.font = Math.max(7, Math.round(r * 0.13)) + "px sans-serif"
                    ctx.fillText("33 RPM", cx, cy + r * 0.44)

                    // Tiny registration dot at top
                    ctx.globalAlpha = 0.85
                    ctx.beginPath()
                    ctx.arc(cx, cy - r * 0.80, Math.max(2, r * 0.045), 0, Math.PI * 2)
                    ctx.fill()
                }
            }

            // Circular clipped cover art drawn inside the vinyl label
            Canvas {
                id: coverCanvas
                anchors.fill: parent
                antialiasing: true
                property string loadedUrl: ""
                property bool imageReady: false
                visible: imageReady

                function updateCover() {
                    if (loadedUrl !== "" && loadedUrl !== root.coverUrl) {
                        unloadImage(loadedUrl)
                        loadedUrl = ""
                        imageReady = false
                    }
                    if (root.coverUrl !== "" && loadedUrl !== root.coverUrl) {
                        imageReady = false
                        loadedUrl = root.coverUrl
                        loadImage(loadedUrl)
                    } else if (root.coverUrl === "") {
                        imageReady = false
                    }
                    requestPaint()
                }

                Component.onCompleted: updateCover()
                onImageLoaded: {
                    imageReady = loadedUrl !== "" && isImageLoaded(loadedUrl)
                    requestPaint()
                }
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                Connections {
                    target: root
                    function onCoverUrlChanged() { coverCanvas.updateCover() }
                }

                onPaint: {
                    const ctx = getContext("2d")
                    const w = width
                    const h = height
                    const r = w / 2 - 2
                    ctx.clearRect(0, 0, w, h)
                    if (!imageReady)
                        return

                    ctx.save()
                    ctx.beginPath()
                    ctx.arc(w / 2, h / 2, r, 0, Math.PI * 2)
                    ctx.closePath()
                    ctx.clip()
                    ctx.drawImage(loadedUrl, 2, 2, w - 4, h - 4)
                    ctx.restore()

                    // Subtle rim around the cover art label
                    ctx.beginPath()
                    ctx.arc(w / 2, h / 2, r, 0, Math.PI * 2)
                    ctx.strokeStyle = "rgba(0,0,0,0.45)"
                    ctx.lineWidth = 1.5
                    ctx.stroke()
                }
            }

            // Center spindle hole
            Rectangle {
                anchors.centerIn: parent
                width: Math.max(10, root.discSize * 0.044)
                height: width
                radius: width / 2
                color: "#d4d4d8"
                border.width: 2
                border.color: "#18181b"

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.45
                    height: width
                    radius: width / 2
                    color: "#09090b"
                }
            }
        }
    }

    // Stationary overhead light reflection on top of the spinning record
    Canvas {
        id: sheenCanvas
        width: root.discSize
        height: root.discSize
        x: root.discCenterX - width / 2
        y: root.discCenterY - height / 2
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            const w = width
            const h = height
            const cx = w / 2
            const cy = h / 2
            const outerR = w / 2 - 2
            const innerR = root.labelSize / 2 + 2

            ctx.clearRect(0, 0, w, h)
            ctx.save()
            ctx.beginPath()
            ctx.arc(cx, cy, outerR, 0, Math.PI * 2)
            ctx.arc(cx, cy, innerR, 0, Math.PI * 2, true)
            ctx.clip()

            // Soft feathered vinyl specular wedges across upper-left and lower-right
            function drawSheenWedge(centerAngle, halfSpan, peakAlpha) {
                const steps = 20
                for (let i = 0; i < steps; ++i) {
                    const t = i / (steps - 1)
                    const angle = centerAngle - halfSpan + t * halfSpan * 2
                    const bell = Math.sin(t * Math.PI)
                    const alpha = peakAlpha * bell * bell
                    const stepW = (halfSpan * 2) / steps + 0.015
                    ctx.fillStyle = "rgba(255,255,255," + alpha.toFixed(4) + ")"
                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.arc(cx, cy, outerR, angle - stepW / 2, angle + stepW / 2)
                    ctx.closePath()
                    ctx.fill()
                }
            }

            drawSheenWedge(-Math.PI * 0.68, 0.34, 0.095)
            drawSheenWedge(Math.PI * 0.32, 0.30, 0.075)

            ctx.restore()
        }
    }

    // Minimalist tonearm pivoted at the upper right of the platter
    Item {
        id: tonearmMount
        readonly property real pivotX: root.discCenterX + root.discSize * 0.54
        readonly property real pivotY: root.discCenterY - root.discSize * 0.36
        readonly property real armLength: root.discSize * 0.62

        x: pivotX
        y: pivotY
        width: 1
        height: 1

        // Resting off the disc at -24 deg; tracks from +17 deg to +35 deg while playing.
        rotation: root.spinning
                  ? 17 + Math.max(0, Math.min(1, root.progress)) * 18
                  : -18

        Behavior on rotation {
            NumberAnimation {
                duration: 460
                easing.type: Easing.OutCubic
            }
        }

        // Counterweight behind the pivot
        Rectangle {
            x: -8
            y: -tonearmMount.armLength * 0.20
            width: 16
            height: 22
            radius: 3
            color: root.lightTheme ? "#52525b" : "#3f3f46"
            border.width: 1
            border.color: root.lightTheme ? "#27272a" : "#71717a"
        }

        // Tonearm tube extending down toward the grooves
        Rectangle {
            x: -2.5
            y: -tonearmMount.armLength * 0.14
            width: 5
            height: tonearmMount.armLength * 0.94
            radius: 2.5
            color: root.lightTheme ? "#3f3f46" : "#d4d4d8"
        }

        // Angled headshell & cartridge
        Item {
            x: 0
            y: tonearmMount.armLength * 0.78
            rotation: 24

            Rectangle {
                x: -6
                y: -2
                width: 12
                height: 26
                radius: 2
                color: root.lightTheme ? "#18181b" : "#27272a"
                border.width: 1
                border.color: root.lightTheme ? "#52525b" : "#71717a"

                // Tiny stylus indicator strip in accent color
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 3
                    width: 6
                    height: 3
                    radius: 1
                    color: root.spinning ? root.accentColor : "#71717a"
                }
            }
        }
    }

    // Fixed pivot gimbal ring drawn above the tonearm joint
    Rectangle {
        x: root.discCenterX + root.discSize * 0.54 - width / 2
        y: root.discCenterY - root.discSize * 0.36 - height / 2
        width: 34
        height: 34
        radius: 17
        color: root.lightTheme ? "#e4e4e7" : "#27272a"
        border.width: 2
        border.color: root.lightTheme ? "#a1a1aa" : "#52525b"

        Rectangle {
            anchors.centerIn: parent
            width: 12
            height: 12
            radius: 6
            color: root.spinning ? root.accentColor : (root.lightTheme ? "#71717a" : "#71717a")
        }
    }

    // Click anywhere on the disc to play/pause
    MouseArea {
        x: root.discCenterX - root.discSize / 2
        y: root.discCenterY - root.discSize / 2
        width: root.discSize
        height: root.discSize
        cursorShape: root.hasTrack ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
