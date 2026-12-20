import QtQuick

// Crisp monochrome cinema clapperboard icon for the Omarchy top bar & panel header.
Canvas {
  id: root
  property color iconColor: "#e8edf6"

  onIconColorChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var w = width
    var h = height
    if (w <= 0 || h <= 0) return

    var s = Math.min(w, h)
    var ox = (w - s) * 0.5
    var oy = (h - s) * 0.5

    ctx.strokeStyle = iconColor
    ctx.fillStyle = iconColor
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.lineWidth = Math.max(1.3, s * 0.09)

    // Main slate body
    var bx = ox + s * 0.14
    var by = oy + s * 0.36
    var bw = s * 0.72
    var bh = s * 0.48
    var r = Math.max(1.5, s * 0.08)

    ctx.beginPath()
    ctx.moveTo(bx + r, by)
    ctx.lineTo(bx + bw - r, by)
    ctx.quadraticCurveTo(bx + bw, by, bx + bw, by + r)
    ctx.lineTo(bx + bw, by + bh - r)
    ctx.quadraticCurveTo(bx + bw, by + bh, bx + bw - r, by + bh)
    ctx.lineTo(bx + r, by + bh)
    ctx.quadraticCurveTo(bx, by + bh, bx, by + bh - r)
    ctx.lineTo(bx, by + r)
    ctx.quadraticCurveTo(bx, by, bx + r, by)
    ctx.closePath()
    ctx.stroke()

    // Angled top clapper arm
    ctx.beginPath()
    ctx.moveTo(bx, by)
    ctx.lineTo(bx + bw * 0.96, oy + s * 0.17)
    ctx.lineTo(bx + bw * 0.92, oy + s * 0.30)
    ctx.lineTo(bx + s * 0.02, by)
    ctx.stroke()

    // Diagonal clapper stripes
    ctx.beginPath()
    ctx.moveTo(bx + bw * 0.28, oy + s * 0.29)
    ctx.lineTo(bx + bw * 0.38, oy + s * 0.35)
    ctx.moveTo(bx + bw * 0.58, oy + s * 0.23)
    ctx.lineTo(bx + bw * 0.68, oy + s * 0.31)
    ctx.stroke()

    // Subtle centered play triangle inside slate
    ctx.beginPath()
    ctx.moveTo(ox + s * 0.44, oy + s * 0.49)
    ctx.lineTo(ox + s * 0.62, oy + s * 0.60)
    ctx.lineTo(ox + s * 0.44, oy + s * 0.71)
    ctx.closePath()
    ctx.fill()
  }
}
