pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import qs.Commons as Commons
import "../../js/Effects.js" as Effects
import "../../js/Look.js" as Look

// A row of LEDs playing one light in its own colours, with the same maths as
// the engine (Effects.js), so it shows what the case will do. `offsets` splits
// the row into one run per part, each at its own place in the pattern, as the
// parts of the case are.
//
// It is the one thing in the panel that moves by itself, so it costs little:
// a few new colours a second, and none at all while the panel is closed, the
// strip is scrolled out of sight or motion is reduced (it holds still then).
Item {
    id: root
    property var light: null                 // {effect, colors, floor, spread, reverse, blend} or {gradient, reverse, closed, blend}
    property real period: 40
    property var offsets: [0]
    property bool playing: true              // the panel is open
    property int most: 60
    property string accessibleName: ""

    readonly property bool moves: !!light && Effects.known(String(light.effect || ""))
    readonly property bool running: moves && playing && visible && width > 0 && !Commons.Style.reduceMotion
        && Window.window !== null && Window.window.visible
    readonly property int pitch: Math.max(1, Commons.Style.space(10))
    readonly property int count: Math.max(8, Math.min(most, Math.floor((width - plate.pad * 2) / Math.max(pitch, 6))))
    readonly property real pace: (width - plate.pad * 2) / count
    // Every strip reads the one clock, so two of the same light stay in step.
    // Holding still, it shows a moment that tells the lights apart: a breath
    // at its fullest, the others a third of the way in.
    readonly property real rest: light && light.effect === "breathe" ? 0.5 / Math.max(2, (light.colors || []).length) : 0.3
    property real phase: rest
    property Flickable view: null

    implicitHeight: Commons.Style.space(20)
    Accessible.role: Accessible.Graphic
    Accessible.name: accessibleName

    function draw() {
        const l = light, n = dots.count, moving = !!l && Effects.known(String(l.effect || ""))
        if (n === 0 || (!moving && !(l && Array.isArray(l.gradient) && l.gradient.length > 1))) return
        const runs = moving ? Math.max(1, Math.min(offsets.length, Math.floor(n / 4))) : 1
        let at = 0
        for (let r = 0; r < runs; r++) {
            const size = Math.floor(n * (r + 1) / runs) - at
            const colours = moving
                ? Effects.strip({ effect: l.effect, colors: l.colors, floor: l.floor, spread: l.spread, reverse: l.reverse, blend: l.blend, offset: offsets[r] }, size, phase)
                : Effects.gradient(l.gradient, size, l.closed === true, l.reverse === true, l.blend)
            for (let i = 0; i < size; i++) dots.itemAt(at + i).lamp = colours[i]
            at += size
        }
    }
    function inView() {
        if (!view) return true
        const y = root.mapToItem(view, 0, 0).y
        return y + height > 0 && y < view.height
    }
    function tick() {
        if (!inView()) return
        phase = Effects.phase(Date.now(), period)
        draw()
    }
    onLightChanged: draw()
    onOffsetsChanged: draw()
    onRunningChanged: if (running) tick()
    onRestChanged: if (!running) { phase = rest; draw() }
    Component.onCompleted: {
        for (let p = parent; p; p = p.parent) if (p.contentY !== undefined && p.flickableDirection !== undefined) { view = p; break }
        draw()
    }

    // Slow light needs few frames: a longer round is drawn less often.
    Timer {
        interval: Math.max(66, Math.min(125, root.period * 1000 / 240))
        repeat: true
        running: root.running
        onTriggered: root.tick()
    }

    // Unlit LEDs are black whatever the desktop's theme.
    Rectangle {
        id: plate
        readonly property int pad: Commons.Style.space(5)
        anchors.fill: parent
        radius: Look.cappedRadius(Commons.Style.cornerRadius, height / 2)
        color: "#0b0b0d"
        border.width: 1
        border.color: Look.hairline(Commons.Color.popups.text, Commons.Color.popups.background)
        opacity: root.enabled ? 1 : 0.6

        Repeater {
            id: dots
            model: root.count
            onItemAdded: function(index, item) { if (index === root.count - 1) root.draw() }
            Item {
                id: led
                required property int index
                property color lamp: "transparent"
                readonly property int side: Math.max(3, Math.min(Math.round(root.pace * 0.55), Commons.Style.space(7)))
                x: plate.pad + root.pace * (index + 0.5)
                y: plate.height / 2
                // Its light on the diffuser: one glow, running from LED to LED.
                Rectangle {
                    readonly property int from: Math.round(led.x - root.pace / 2)
                    x: from - led.x
                    y: -height / 2
                    width: Math.round(led.x + root.pace / 2) - from
                    height: Commons.Style.space(12)
                    color: led.lamp
                    opacity: 0.34
                }
                Rectangle {
                    x: -width / 2
                    y: -height / 2
                    width: led.side
                    height: width
                    radius: width / 2
                    color: led.lamp
                }
            }
        }
    }
}
