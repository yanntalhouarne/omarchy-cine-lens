import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// Clickable Where to Watch streaming & rent/buy provider badge with offline Canvas brand logos.
// Draws crisp vector icons for Netflix, HBO Max, Disney+, Prime Video, Apple TV+, Hulu,
// Peacock, Paramount+, YouTube TV, Crunchyroll, Plex, Fandango, Tubi, Pluto TV, MUBI, etc.
Rectangle {
  id: root

  required property var provider
  property string freeLabel: "Free"
  property color themeAccent: Commons.Color.accent
  property color themeFg: Commons.Color.popups.text
  property color themeMuted: Commons.Color.muted

  signal clicked()

  readonly property string brand: String((provider && provider.brand) || "generic")
  readonly property string label: String((provider && provider.name) || "")
  readonly property string kind: String((provider && provider.kind) || "stream")
  readonly property string price: String((provider && provider.price) || "")
  readonly property bool isRentBuy: kind === "rent" || kind === "buy"
  readonly property bool isFree: kind === "free"

  radius: Math.min(Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(5), Style.space(6))
  implicitWidth: row.implicitWidth + Style.space(14)
  implicitHeight: Style.space(28)

  color: {
    if (ma.containsMouse) return Qt.rgba(themeAccent.r, themeAccent.g, themeAccent.b, 0.16)
    return isRentBuy
      ? Qt.rgba(themeFg.r, themeFg.g, themeFg.b, 0.04)
      : Qt.rgba(themeFg.r, themeFg.g, themeFg.b, 0.075)
  }
  border.width: Style.spacing.hairline
  border.color: {
    if (ma.containsMouse) return Qt.rgba(themeAccent.r, themeAccent.g, themeAccent.b, 0.72)
    return isRentBuy
      ? Qt.rgba(themeFg.r, themeFg.g, themeFg.b, 0.12)
      : Qt.rgba(themeFg.r, themeFg.g, themeFg.b, 0.18)
  }

  RowLayout {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(6)

    Canvas {
      id: logo
      Layout.preferredWidth: Style.space(16)
      Layout.preferredHeight: Style.space(16)
      property string brandId: root.brand
      onBrandIdChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()

      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var w = width
        var h = height
        if (w <= 0 || h <= 0) return

        function roundRect(x, y, rw, rh, rad) {
          ctx.beginPath()
          ctx.moveTo(x + rad, y)
          ctx.lineTo(x + rw - rad, y)
          ctx.quadraticCurveTo(x + rw, y, x + rw, y + rad)
          ctx.lineTo(x + rw, y + rh - rad)
          ctx.quadraticCurveTo(x + rw, y + rh, x + rw - rad, y + rh)
          ctx.lineTo(x + rad, y + rh)
          ctx.quadraticCurveTo(x, y + rh, x, y + rh - rad)
          ctx.lineTo(x, y + rad)
          ctx.quadraticCurveTo(x, y, x + rad, y)
          ctx.closePath()
        }

        if (brandId === "netflix") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#141414"
          ctx.fill()
          // Iconic Netflix red N ribbon
          ctx.fillStyle = "#b91c1c"
          ctx.fillRect(w * 0.24, h * 0.18, w * 0.16, h * 0.64)
          ctx.fillRect(w * 0.60, h * 0.18, w * 0.16, h * 0.64)
          ctx.fillStyle = "#e50914"
          ctx.beginPath()
          ctx.moveTo(w * 0.24, h * 0.18)
          ctx.lineTo(w * 0.40, h * 0.18)
          ctx.lineTo(w * 0.76, h * 0.82)
          ctx.lineTo(w * 0.60, h * 0.82)
          ctx.closePath()
          ctx.fill()
        } else if (brandId === "max") {
          // HBO Max royal indigo badge with crisp geometric M-arc & dot
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#1d4ed8"
          ctx.fill()
          ctx.strokeStyle = "#ffffff"
          ctx.lineWidth = Math.max(1.5, w * 0.12)
          ctx.lineCap = "round"
          ctx.lineJoin = "round"
          ctx.beginPath()
          ctx.moveTo(w * 0.22, h * 0.72)
          ctx.lineTo(w * 0.22, h * 0.30)
          ctx.lineTo(w * 0.50, h * 0.56)
          ctx.lineTo(w * 0.78, h * 0.30)
          ctx.lineTo(w * 0.78, h * 0.72)
          ctx.stroke()
        } else if (brandId === "disney") {
          // Disney+ deep navy with signature cyan sweeping arc + star dot
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#113ccf"
          ctx.fill()
          ctx.strokeStyle = "#38bdf8"
          ctx.lineWidth = Math.max(1.4, w * 0.10)
          ctx.lineCap = "round"
          ctx.beginPath()
          ctx.moveTo(w * 0.18, h * 0.56)
          ctx.quadraticCurveTo(w * 0.50, h * 0.14, w * 0.82, h * 0.54)
          ctx.stroke()
          // Plus mark underneath
          ctx.fillStyle = "#ffffff"
          ctx.fillRect(w * 0.44, h * 0.50, w * 0.12, h * 0.32)
          ctx.fillRect(w * 0.34, h * 0.60, w * 0.32, h * 0.12)
        } else if (brandId === "prime") {
          // Prime Video cyan tile with signature white smile arrow
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#00a8e1"
          ctx.fill()
          ctx.strokeStyle = "#ffffff"
          ctx.lineWidth = Math.max(1.4, h * 0.12)
          ctx.lineCap = "round"
          ctx.beginPath()
          ctx.moveTo(w * 0.18, h * 0.48)
          ctx.quadraticCurveTo(w * 0.50, h * 0.82, w * 0.80, h * 0.48)
          ctx.stroke()
          ctx.beginPath()
          ctx.moveTo(w * 0.68, h * 0.45)
          ctx.lineTo(w * 0.82, h * 0.47)
          ctx.lineTo(w * 0.76, h * 0.62)
          ctx.stroke()
        } else if (brandId === "apple_tv") {
          // Sleek Apple TV charcoal pill with white rounded screen & play
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#18181b"
          ctx.fill()
          ctx.strokeStyle = "#a1a1aa"
          ctx.lineWidth = 1.0
          ctx.stroke()
          ctx.fillStyle = "#ffffff"
          ctx.beginPath()
          ctx.moveTo(w * 0.38, h * 0.28)
          ctx.lineTo(w * 0.72, h * 0.50)
          ctx.lineTo(w * 0.38, h * 0.72)
          ctx.closePath()
          ctx.fill()
        } else if (brandId === "hulu") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#1ce783"
          ctx.fill()
          ctx.fillStyle = "#0b141a"
          ctx.fillRect(w * 0.26, h * 0.22, w * 0.16, h * 0.56)
          ctx.fillRect(w * 0.42, h * 0.45, w * 0.30, h * 0.14)
          ctx.fillRect(w * 0.56, h * 0.45, w * 0.16, h * 0.33)
        } else if (brandId === "peacock") {
          // 6 colorful feathers fanning upward (Qt ellipse takes bounding box)
          var cols = ["#facc15", "#fb923c", "#ef4444", "#a855f7", "#3b82f6", "#22c55e"]
          var pcx = w * 0.5
          var pcy = h * 0.78
          for (var i = 0; i < 6; i++) {
            var ang = -Math.PI + 0.34 + i * ((Math.PI - 0.68) / 5)
            ctx.save()
            ctx.translate(pcx, pcy)
            ctx.rotate(ang + Math.PI * 0.5)
            ctx.fillStyle = cols[i]
            ctx.beginPath()
            ctx.ellipse(-w * 0.08, -h * 0.56, w * 0.16, h * 0.36)
            ctx.fill()
            ctx.restore()
          }
        } else if (brandId === "paramount") {
          // Paramount royal blue tile with white mountain peak + star dots
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#0064ff"
          ctx.fill()
          ctx.fillStyle = "#ffffff"
          ctx.beginPath()
          ctx.moveTo(w * 0.20, h * 0.80)
          ctx.lineTo(w * 0.50, h * 0.34)
          ctx.lineTo(w * 0.80, h * 0.80)
          ctx.closePath()
          ctx.fill()
          ctx.beginPath()
          ctx.arc(w * 0.50, h * 0.20, w * 0.06, 0, Math.PI * 2)
          ctx.arc(w * 0.31, h * 0.29, w * 0.05, 0, Math.PI * 2)
          ctx.arc(w * 0.69, h * 0.29, w * 0.05, 0, Math.PI * 2)
          ctx.fill()
        } else if (brandId === "youtube_tv" || brandId === "youtube") {
          roundRect(0.5, 1.5, w - 1, h - 3, 3.5)
          ctx.fillStyle = "#e11d48"
          ctx.fill()
          ctx.fillStyle = "#ffffff"
          ctx.beginPath()
          ctx.moveTo(w * 0.39, h * 0.30)
          ctx.lineTo(w * 0.70, h * 0.50)
          ctx.lineTo(w * 0.39, h * 0.70)
          ctx.closePath()
          ctx.fill()
        } else if (brandId === "crunchyroll") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#f47521"
          ctx.fill()
          ctx.fillStyle = "#ffffff"
          ctx.beginPath()
          ctx.arc(w * 0.50, h * 0.50, w * 0.30, 0, Math.PI * 2)
          ctx.fill()
          ctx.fillStyle = "#f47521"
          ctx.beginPath()
          ctx.arc(w * 0.58, h * 0.46, w * 0.17, 0, Math.PI * 2)
          ctx.fill()
        } else if (brandId === "plex") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#1e222a"
          ctx.fill()
          ctx.fillStyle = "#e5a00d"
          ctx.beginPath()
          ctx.moveTo(w * 0.30, h * 0.20)
          ctx.lineTo(w * 0.52, h * 0.20)
          ctx.lineTo(w * 0.74, h * 0.50)
          ctx.lineTo(w * 0.52, h * 0.80)
          ctx.lineTo(w * 0.30, h * 0.80)
          ctx.lineTo(w * 0.52, h * 0.50)
          ctx.closePath()
          ctx.fill()
        } else if (brandId === "fandango") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#ea580c"
          ctx.fill()
          ctx.fillStyle = "#ffffff"
          ctx.fillRect(w * 0.28, h * 0.22, w * 0.46, h * 0.15)
          ctx.fillRect(w * 0.28, h * 0.22, w * 0.16, h * 0.56)
          ctx.fillRect(w * 0.28, h * 0.46, w * 0.36, h * 0.14)
        } else if (brandId === "tubi") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#4c1d95"
          ctx.fill()
          ctx.fillStyle = "#fde047"
          ctx.beginPath()
          ctx.arc(w * 0.50, h * 0.50, w * 0.26, 0, Math.PI * 2)
          ctx.fill()
        } else if (brandId === "pluto") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#18181b"
          ctx.fill()
          ctx.fillStyle = "#facc15"
          ctx.beginPath()
          ctx.arc(w * 0.50, h * 0.50, w * 0.28, 0, Math.PI * 2)
          ctx.fill()
        } else if (brandId === "google_play") {
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#1e293b"
          ctx.fill()
          ctx.fillStyle = "#34d399"
          ctx.beginPath()
          ctx.moveTo(w * 0.30, h * 0.22)
          ctx.lineTo(w * 0.76, h * 0.50)
          ctx.lineTo(w * 0.30, h * 0.78)
          ctx.closePath()
          ctx.fill()
        } else {
          // Clean generic streaming mark
          roundRect(0.5, 0.5, w - 1, h - 1, 3.5)
          ctx.fillStyle = "#334155"
          ctx.fill()
          ctx.fillStyle = "#38bdf8"
          ctx.beginPath()
          ctx.moveTo(w * 0.36, h * 0.28)
          ctx.lineTo(w * 0.72, h * 0.50)
          ctx.lineTo(w * 0.36, h * 0.72)
          ctx.closePath()
          ctx.fill()
        }
      }
    }

    PlainText {
      text: root.label
      color: root.themeFg
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: !root.isRentBuy
    }

    PlainText {
      visible: root.isFree || root.price.length > 0
      text: root.isFree ? root.freeLabel : root.price
      color: root.isFree ? "#34d399" : root.themeMuted
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: root.isFree
    }

    PlainText {
      text: "󰏌"
      color: ma.containsMouse ? root.themeAccent : root.themeMuted
      font.family: Style.font.family
      font.pixelSize: Math.max(9, Style.font.caption - 1)
    }
  }

  MouseArea {
    id: ma
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
