pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import "../../js/Look.js" as Look

// Panel text with WCAG AA contrast protection against the active Omarchy theme
// popup surface. Tones: "text" | "muted" | "accent" | "urgent".
Text {
    property string tone: "text"
    readonly property color toneColor: tone === "muted"
        ? Look.readable(Commons.Color.muted, Commons.Color.background, Commons.Color.popups.text, 4.5)
        : tone === "accent"
        ? Look.readable(Commons.Color.accent, Commons.Color.background, Commons.Color.popups.text, 4.5)
        : tone === "urgent"
        ? Look.readable(Commons.Color.urgent, Commons.Color.background, Commons.Color.popups.text, 4.5)
        : Commons.Color.popups.text

    textFormat: Text.PlainText
    color: toneColor
    font.family: Commons.Style.fontFamily
    font.pixelSize: Commons.Style.font.body
    font.features: { "tnum": 1 }
    wrapMode: Text.Wrap
    Accessible.role: Accessible.StaticText
    Accessible.name: text
}
