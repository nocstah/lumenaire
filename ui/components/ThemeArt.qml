pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Look.js" as Look

// Theme preview image (cached webp built by `lumenaire previews`) with LED
// swatch gradient/stripes as an instant fallback. Supports center-cover crop
// so taller hero and overlay cards never stretch artwork, with proper
// Canvas.unloadImage lifecycle cleanup.
Item {
    id: root
    property var theme: ({})
    property string ring: ""          // "" | "active"
    property bool borderless: false
    property int customRadius: -1
    property bool cover: false
    property bool topOnly: false

    readonly property string src: theme && theme.preview
        ? Commons.Util.fileUrl(Format.normPath(theme.preview)) + "?v=" + (theme.preview_mtime || 0) : ""
    readonly property var swatch: theme && theme.swatch ? theme.swatch : []
    readonly property int radius: customRadius >= 0
        ? customRadius : Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(10))
    readonly property bool useCanvas: radius > 0
    Accessible.ignored: true

    Image {
        id: probe
        visible: false
        source: root.useCanvas ? root.src : ""
        asynchronous: false
        cache: true
    }

    // Swatch gradient fallback behind sharp image.
    Item {
        anchors.fill: parent
        visible: !root.useCanvas && (root.src === "" || sharpImage.status !== Image.Ready)
        Repeater {
            model: root.swatch.length ? root.swatch : [String(Commons.Color.background)]
            Rectangle {
                required property var modelData
                required property int index
                readonly property int count: Math.max(1, root.swatch.length)
                x: 0
                y: Math.round(index * root.height / count)
                width: root.width
                height: Math.round((index + 1) * root.height / count) - y
                color: String(modelData)
            }
        }
    }

    Ui.SizedImage {
        id: sharpImage
        anchors.fill: parent
        visible: !root.useCanvas && root.src !== ""
        url: !root.useCanvas ? root.src : ""
        crop: root.cover
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: root.useCanvas
        property string loadedSrc: ""

        function syncSource() {
            if (!root.useCanvas) {
                if (loadedSrc !== "") { unloadImage(loadedSrc); loadedSrc = "" }
                return
            }
            if (loadedSrc !== "" && loadedSrc !== root.src) {
                unloadImage(loadedSrc)
                loadedSrc = ""
            }
            if (root.src !== "" && loadedSrc !== root.src) {
                loadedSrc = root.src
                loadImage(root.src)
            }
            requestPaint()
        }

        Component.onCompleted: syncSource()
        Component.onDestruction: if (loadedSrc !== "") { unloadImage(loadedSrc); loadedSrc = "" }
        onImageLoaded: requestPaint()
        onWidthChanged: if (root.useCanvas) requestPaint()
        onHeightChanged: if (root.useCanvas) requestPaint()
        onPaint: {
            if (!root.useCanvas || width <= 0 || height <= 0) return
            const ctx = getContext("2d")
            ctx.reset()
            ctx.beginPath()
            if (root.topOnly && root.radius > 0) {
                const r = Math.min(root.radius, width / 2, height / 2)
                ctx.moveTo(0, height)
                ctx.lineTo(0, r)
                ctx.arcTo(0, 0, r, 0, r)
                ctx.lineTo(width - r, 0)
                ctx.arcTo(width, 0, width, r, r)
                ctx.lineTo(width, height)
                ctx.closePath()
            } else {
                ctx.roundedRect(0, 0, width, height, root.radius, root.radius)
            }
            ctx.clip()
            if (root.src !== "" && isImageLoaded(root.src)) {
                if (root.cover && probe.implicitWidth > 0 && probe.implicitHeight > 0) {
                    const ia = probe.implicitWidth / probe.implicitHeight
                    const ba = width / height
                    let dw = width, dh = height
                    if (ia > ba) { dh = height; dw = height * ia }
                    else { dw = width; dh = width / ia }
                    ctx.drawImage(root.src, (width - dw) / 2, (height - dh) / 2, dw, dh)
                } else {
                    ctx.drawImage(root.src, 0, 0, width, height)
                }
                return
            }
            const list = root.swatch.length ? root.swatch : [String(Commons.Color.background)]
            if (list.length >= 2) {
                const grad = ctx.createLinearGradient(0, 0, width, height)
                for (let i = 0; i < list.length; i++) grad.addColorStop(i / (list.length - 1), String(list[i]))
                ctx.fillStyle = grad
                ctx.fillRect(0, 0, width, height)
            } else {
                ctx.fillStyle = String(list[0])
                ctx.fillRect(0, 0, width, height)
            }
        }
    }

    onSrcChanged: canvas.syncSource()
    onUseCanvasChanged: canvas.syncSource()
    onSwatchChanged: if (useCanvas) canvas.requestPaint()

    Rectangle {
        visible: !root.borderless
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: root.ring === "active" ? Math.max(1, Commons.Style.space(2)) : 1
        border.color: root.ring === "active" ? Commons.Color.accent : Look.strongBorder(Commons.Color.popups.text, Commons.Color.popups.background)
    }
}
