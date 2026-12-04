pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Screen media thumbnail: Ui.SizedImage when sharp & rectangular (zero Canvas,
// DPR-bounded decode) and clipped Canvas with unloadImage cleanup when rounded
// or circular (works identically on GPU and software renderers).
Item {
    id: root
    property string source: ""
    property string fit: "cover"        // cover | contain
    property bool round: false
    property string glyph: Icons.MONITOR
    property string ring: ""            // "" | "changed"
    property real dim: 0
    property string thumbState: ""

    readonly property bool usable: thumbState !== "pending" && thumbState !== "running" && thumbState !== "failed"
    readonly property string src: source === "" || !usable ? ""
        : (source.charAt(0) === "/" ? Commons.Util.fileUrl(Format.normPath(source)) : source) + (thumbState !== "" ? "?v=" + thumbState : "")
    readonly property int radius: round
        ? Math.floor(Math.min(width, height) / 2)
        : Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(8))
    readonly property bool useCanvas: round || radius > 0
    readonly property bool shown: useCanvas
        ? (src !== "" && natural.status === Image.Ready && natural.implicitWidth > 0)
        : (src !== "" && sharpImage.status === Image.Ready)
    Accessible.ignored: true

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: Look.surfaceFill(Commons.Color.popups.text, Commons.Color.accent)
    }

    Label {
        anchors.centerIn: parent
        visible: !root.shown && root.glyph !== ""
        text: root.glyph
        tone: "muted"
        font.pixelSize: Math.max(Commons.Style.font.body, Math.min(Commons.Style.font.iconLarge * 1.5, Math.round(Math.min(root.width, root.height) * 0.36)))
        wrapMode: Text.NoWrap
        Accessible.ignored: true
    }

    // Fast path for sharp rectangular tiles (default Omarchy Style.cornerRadius === 0).
    Ui.SizedImage {
        id: sharpImage
        anchors.fill: parent
        visible: !root.useCanvas && root.src !== ""
        url: !root.useCanvas ? root.src : ""
        crop: root.fit !== "contain"
    }

    // Natural size probe only needed on the Canvas path.
    Image {
        id: natural
        visible: false
        source: root.useCanvas ? root.src : ""
        asynchronous: false
        cache: true
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: root.useCanvas && root.shown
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
            if (!root.useCanvas || width <= 0 || height <= 0 || !root.shown || !isImageLoaded(root.src)) return
            const ctx = getContext("2d")
            ctx.reset()
            ctx.beginPath()
            if (root.round) ctx.ellipse(0, 0, width, height)
            else ctx.roundedRect(0, 0, width, height, root.radius, root.radius)
            ctx.clip()
            const ia = natural.implicitWidth / Math.max(1, natural.implicitHeight)
            const ba = width / Math.max(1, height)
            const cover = root.fit !== "contain"
            let dw = width, dh = height
            if ((ia > ba) === cover) { dh = height; dw = height * ia }
            else { dw = width; dh = width / ia }
            ctx.drawImage(root.src, (width - dw) / 2, (height - dh) / 2, dw, dh)
        }
    }

    onSrcChanged: canvas.syncSource()
    onUseCanvasChanged: canvas.syncSource()
    onFitChanged: if (useCanvas) canvas.requestPaint()
    onShownChanged: if (useCanvas) canvas.requestPaint()

    Rectangle {
        anchors.fill: parent
        visible: root.dim > 0
        radius: root.radius
        color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, root.dim)
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: root.ring === "changed" ? Math.max(1, Commons.Style.space(2)) : 1
        border.color: root.ring === "changed" ? Commons.Color.accent : Look.strongBorder(Commons.Color.popups.text)
    }
}
