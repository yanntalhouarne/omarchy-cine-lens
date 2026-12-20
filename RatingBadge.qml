import QtQuick

// Procedural vector brand icon for IMDb (gold pill), Rotten Tomatoes (Fresh red tomato
// or Rotten green splat), and Popcornmeter / Audience (popcorn tub). Zero remote images.
Canvas {
  id: root
  property string kind: "imdb" // "imdb" | "rt_fresh" | "rt_rotten" | "rt_none" | "popcorn"

  onKindChanged: requestPaint()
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

    if (kind === "imdb") {
      // Iconic IMDb golden yellow star badge
      roundRect(1, 2, w - 2, h - 4, 4)
      ctx.fillStyle = "#f5c518"
      ctx.fill()
      // Crisp dark 5-point star centered inside
      var cx = w * 0.5
      var cy = h * 0.52
      var outerR = Math.min(w, h) * 0.30
      var innerR = outerR * 0.44
      ctx.fillStyle = "#111318"
      ctx.beginPath()
      for (var i = 0; i < 10; i++) {
        var r = (i % 2 === 0) ? outerR : innerR
        var a = -Math.PI / 2 + i * (Math.PI / 5)
        var px = cx + Math.cos(a) * r
        var py = cy + Math.sin(a) * r
        if (i === 0) ctx.moveTo(px, py)
        else ctx.lineTo(px, py)
      }
      ctx.closePath()
      ctx.fill()
    } else if (kind === "rt_fresh" || kind === "rt_none") {
      // Iconic plump red tomato with green leafy crown & stem (muted if unavailable)
      // Note: Qt Context2D.ellipse(x, y, w, h) uses bounding box, not center+radii.
      var tcx = w * 0.5
      var tcy = h * 0.58
      var rx = w * 0.40
      var ry = h * 0.34
      ctx.fillStyle = (kind === "rt_fresh") ? "#fa320a" : "#64748b"
      ctx.beginPath()
      ctx.ellipse(tcx - rx, tcy - ry, rx * 2, ry * 2)
      ctx.fill()
      // Subtle glossy highlight on upper-left cheek
      ctx.fillStyle = "rgba(255,255,255,0.30)"
      ctx.beginPath()
      ctx.ellipse(tcx - rx * 0.56, tcy - ry * 0.48, rx * 0.40, ry * 0.28)
      ctx.fill()
      // Green calyx leaves hugging the top of the tomato
      ctx.fillStyle = (kind === "rt_fresh") ? "#22c55e" : "#94a3b8"
      ctx.beginPath()
      ctx.moveTo(tcx, tcy - ry * 0.92)
      ctx.lineTo(tcx - rx * 0.54, tcy - ry * 1.10)
      ctx.lineTo(tcx - rx * 0.18, tcy - ry * 0.52)
      ctx.lineTo(tcx, tcy - ry * 0.72)
      ctx.lineTo(tcx + rx * 0.18, tcy - ry * 0.52)
      ctx.lineTo(tcx + rx * 0.54, tcy - ry * 1.10)
      ctx.closePath()
      ctx.fill()
      // Curved green stem
      ctx.strokeStyle = (kind === "rt_fresh") ? "#16a34a" : "#94a3b8"
      ctx.lineWidth = Math.max(1.6, w * 0.085)
      ctx.lineCap = "round"
      ctx.beginPath()
      ctx.moveTo(tcx, tcy - ry * 0.85)
      ctx.quadraticCurveTo(tcx + rx * 0.04, tcy - ry * 1.25, tcx + rx * 0.16, tcy - ry * 1.48)
      ctx.stroke()
    } else if (kind === "rt_rotten") {
      // Iconic green splat for Rotten (< 60%)
      var scx = w * 0.5
      var scy = h * 0.52
      var sr = Math.min(w, h) * 0.38
      ctx.fillStyle = "#65a30d"
      ctx.beginPath()
      for (var k = 0; k < 14; k++) {
        var ang = k * (Math.PI * 2 / 14)
        var rad = (k % 2 === 0) ? sr : sr * 0.56
        var sx = scx + Math.cos(ang) * rad
        var sy = scy + Math.sin(ang) * rad
        if (k === 0) ctx.moveTo(sx, sy)
        else ctx.lineTo(sx, sy)
      }
      ctx.closePath()
      ctx.fill()
      ctx.fillStyle = "#bef264"
      ctx.beginPath()
      ctx.arc(scx - sr * 0.18, scy - sr * 0.16, sr * 0.18, 0, Math.PI * 2)
      ctx.fill()
    }
  }
}
