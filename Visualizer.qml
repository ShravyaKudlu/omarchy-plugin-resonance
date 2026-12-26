import QtQuick

// Audio spectrum canvas: one of `styles` (wave default) from cava barValues.
// Inputs: barValues 0..barMax, barCount, barMax, foreground, visualStyle, dead.
// Paint errors degrade to wave — a bad frame can never crash the bar.
Canvas {
  id: viz

  readonly property var styles: [
    "wave", "bars", "bloom", "blocks", "dots", "blob",
    "radar", "tide", "stars", "helix", "aurora", "lightning",
    "particles", "pulse", "ecg", "vinyl", "prism", "cascade", "kaleido", "plinko", "formation", "pendulum", "spiral"
  ]

  property var barValues: []
  property var smt: []
  property int barCount: 12
  property int barMax: 7
  property color foreground: "transparent"
  property string visualStyle: "wave"
  property bool dead: false
  property int frameRate: 30
  // Display gain from the sensitivity setting (0.6 calm .. 1.6 wild).
  property real sensitivity: 1.0

  // Animation clock (seconds) for the motion styles.
  property real phase: 0
  // Per-style scratch state, lazily seeded by the painters that need it.
  property var particles: []
  property var pulseRings: []
  property var plinkoBalls: []
  property var plinkoBins: []
  property var flockList: []
  property var formationList: []
  property var flockTargets: null
  property int lightSeed: 1
  property real pulseEnv: 0
  property real pulseFlash: 0
  property real pulseLastBeat: -10
  // Spectrogram history (newest last): music-gated scroll + kick flash.
  property var specHist: []
  property real specAcc: 0
  property real specFlash: 0
  property real specLastKick: -10
  // Auto-gain ceiling: quiet passages bloom, never murky.
  property real specMax: 0
  // ECG sweep 0..1, incremental so speed glides with the music.
  property real ecgHead: 0
  // Helix twist angle, incremental: faster when loud.
  property real helixTwist: 0
  // Kick recoil: 1 on downbeats, decays; twist surges back through it.
  property real helixRecoil: 0
  property real helixLastKick: -10
  // Four ball state: independent elastic motion with beat-driven bounce.
  // Stars kick flash: 1 per downbeat, decays; sparkles ignite through it.
  property real starFlash: 0
  property real starLastKick: -10
  // Starfield lifecycle: positions + ages; old stars reborn elsewhere.
  property var starPos: []
  property var starAge: []
  // Lightning flash: white-out on every downbeat, fast decay.
  property real lightFlash: 0
  property real lightLastKick: -10
  // Strike mode 0 jagged / 2 spear + flow dir; rolled per strike.
  property int lightMode: 0
  property int lightModeLeft: 0
  property real lightTilt: 0
  property int lightFlow: 1
  // Orbit spin (incremental whirl) + kick flash/front + groove envelope.
  // Dots spring memory: one position + velocity per dot.
  property var dotY: []
  property var dotV: []
  // Tide offsets + spring recoil (kicks knock back, spring returns).
  property var tideOff: [0, 0]
  property real tideRD: 0
  property real tideRV: 0
  property real tideLastKick: -10
  // Groove envelope (fast attack, slow release) + kick flash.
  property real tideEnv: 0
  property real tideFlash: 0
  property real blobPhase: 0

  onBarValuesChanged: {
    if (!viz.isAnimatedStyle(viz.visualStyle)) viz.requestPaint()
  }
  onVisualStyleChanged: viz.requestPaint()

  function isAnimatedStyle(s) {
    return s === "particles" || s === "blob" || s === "pulse" || s === "cascade"
      || s === "ecg" || s === "stars" || s === "aurora" || s === "kaleido"
      || s === "helix" || s === "dots" || s === "bloom"
      || s === "tide" || s === "lightning"
      || s === "pendulum" || s === "spiral" || s === "plinko" || s === "formation"
  }

  // Motion clock (~30fps) for the motion styles: cava-fed styles repaint on
  // each audio frame; the others keep animating in silence.
  Timer {
    interval: Math.max(16, Math.round(1000 / Math.max(1, viz.frameRate)))
    repeat: true
    running: viz.visible && !viz.dead
    onTriggered: {
      viz.phase += 0.05
      var s = viz.visualStyle
      // ECG head: crawls in silence, races loud (incremental = smooth).
      if (s === "ecg") {
        try {
          viz.ecgHead = (viz.ecgHead + 0.004 + viz.average() * 0.016 + viz.bassLevel() * 0.010) % 1
        } catch (e) { viz.ecgHead = (viz.ecgHead + 0.004) % 1 }
      }
      // Stars kick flash: one clean trigger per downbeat, fast decay.
      if (s === "stars") {
        try {
          if (viz.bassLevel() > 0.55 && (viz.phase - viz.starLastKick) > 0.5) {
            viz.starLastKick = viz.phase
            viz.starFlash = 1
          }
          viz.starFlash = (viz.starFlash || 0) * 0.88
        } catch (e) { viz.starFlash = (viz.starFlash || 0) * 0.88 }
      }
      // Lightning flash: white-out on every downbeat, fast decay.
      if (s === "lightning") {
        try {
          if (viz.bassLevel() > 0.55 && (viz.phase - viz.lightLastKick) > 0.5) {
            viz.lightLastKick = viz.phase
            viz.lightFlash = 1
          }
          viz.lightFlash = (viz.lightFlash || 0) * 0.85
        } catch (e) { viz.lightFlash = (viz.lightFlash || 0) * 0.85 }
      }
      // Tide: one shared kick trigger drives recoil + swell; blob breathes slow.
      if (s === "tide" || s === "blob") {
        try {
          var te = Math.max(viz.average(), viz.bassLevel())
          if (s === "tide") {
            var tenv = viz.tideEnv || 0
            tenv += (te - tenv) * (te > tenv ? 0.5 : 0.08)
            viz.tideEnv = tenv
            if (te > 0.55 && (viz.phase - viz.tideLastKick) > 0.6) {
              viz.tideLastKick = viz.phase
              viz.tideRV = (viz.tideRV || 0) - (0.15 + te * 0.15)
              viz.tideFlash = 1
            }
            viz.tideFlash = (viz.tideFlash || 0) * 0.86
            var tRx = viz.tideRD || 0, tRv = viz.tideRV || 0
            tRv += (-0.06 * tRx - 0.14 * tRv)
            tRx += tRv
            viz.tideRD = tRx
            viz.tideRV = tRv
            for (var to = 0; to < 2; to++)
              viz.tideOff[to] += (0.028 + tenv * 0.05) * (to === 0 ? 0.55 : 1.55) + tRv
          } else {
            viz.blobPhase = viz.blobPhase + 0.05 + te * 0.08
          }
        } catch (e) {}
      }
      // Cascade history: music-gated snapshots feeding the waterfall.
      if (s === "cascade") {
        try {
          var se = Math.max(viz.average(), viz.bassLevel())
          viz.specAcc = (viz.specAcc || 0) + 0.5 + se * 1.8
          if (viz.specAcc >= 1) {
            viz.specAcc = 0
            var snap = []
            var prev = viz.specHist.length > 0 ? viz.specHist[viz.specHist.length - 1] : null
            for (var sh = 0; sh < viz.smt.length; sh++) {
              var nv = viz.smt[sh] || 0
              var pv = prev ? (prev[sh] || 0) : nv
              snap.push(pv + (nv - pv) * 0.6)
            }
            viz.specHist.push(snap)
            while (viz.specHist.length > 42) viz.specHist.shift()
          }
        } catch (e) {}
      }
      // Helix: drifts in silence, spins up loud, recoils on kicks.
      if (s === "helix") {
        try {
          var hb = viz.bassLevel()
          if (hb > 0.55 && (viz.phase - viz.helixLastKick) > 0.6) {
            viz.helixLastKick = viz.phase
            viz.helixRecoil = 1
          }
          viz.helixRecoil = (viz.helixRecoil || 0) * 0.90
          viz.helixTwist = viz.helixTwist
            + (0.03 + viz.average() * 0.10 + hb * 0.06) * (1 - 2.2 * viz.helixRecoil)
        } catch (e) { viz.helixTwist = viz.helixTwist + 0.03 }
      }
      if (viz.isAnimatedStyle(s))
        viz.requestPaint()
    }
  }

  // Level 0..1 per bin (pow 0.7 lifts mids); sensitivity gain first.
  function slevel(i) {
    try { return smt[i] || 0 } catch (e) { return 0 }
  }
  function savg() {
    var sum = 0
    for (var i = 0; i < smt.length; i++) sum += smt[i]
    return smt.length > 0 ? sum / smt.length : 0
  }
  function level(i) {
    try {
      var f = Math.min(1, (barValues[i] || 0) / barMax * (sensitivity || 1))
      return Math.pow(f, 0.7)
    } catch (e) { return 0 }
  }
  function average() {
    var sum = 0
    for (var i = 0; i < barCount; i++) sum += level(i)
    return sum / Math.max(1, barCount)
  }
  function bassLevel() {
    try { return (level(0) + level(1) + level(2)) / 3 } catch (e) { return 0 }
  }

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    ctx.clearRect(0, 0, width, height)
    var vals = barValues
    if (!vals || vals.length < 2) return
    // Smoothed levels (fast attack, slow release) shared by calm styles.
    if (!smt || smt.length !== barValues.length) {
      smt = []
      for (var si2 = 0; si2 < barValues.length; si2++) smt.push(0)
    }
    for (var sj = 0; sj < barValues.length; sj++) {
      var lv = level(sj)
      smt[sj] += (lv - smt[sj]) * (lv > smt[sj] ? 0.5 : 0.18)
    }
    try {
      if (visualStyle === "bars") paintBars(ctx)
      else if (visualStyle === "bloom") paintBloom(ctx)
      else if (visualStyle === "blocks") paintBlocks(ctx)
      else if (visualStyle === "dots") paintDots(ctx)
      else if (visualStyle === "blob") paintBlob(ctx)
      else if (visualStyle === "radar") paintRadar(ctx)
      else if (visualStyle === "tide") paintTide(ctx)
      else if (visualStyle === "stars") paintStars(ctx)
      else if (visualStyle === "helix") paintHelix(ctx)
      else if (visualStyle === "aurora") paintAurora(ctx)
      else if (visualStyle === "lightning") paintLightning(ctx)
      else if (visualStyle === "kaleido") paintKaleido(ctx)
      else if (visualStyle === "plinko") paintPlinko(ctx)
      else if (visualStyle === "formation") paintFormation(ctx)
      else if (visualStyle === "pendulum") paintPendulum(ctx)
      else if (visualStyle === "spiral") paintSpiral(ctx)
      else if (visualStyle === "particles") paintParticles(ctx)
      else if (visualStyle === "cascade") paintCascade(ctx)
      else if (visualStyle === "pulse") paintPulse(ctx)
      else if (visualStyle === "ecg") paintEcg(ctx)
      else if (visualStyle === "vinyl") paintVinyl(ctx)
      else if (visualStyle === "prism") paintPrism(ctx)
      else paintWave(ctx)
    } catch (e) { try { paintWave(ctx) } catch (e2) {} }
  }

  // Halo: circular spectrum ring slowly rotating around a hollow center
  // (sized for a glyph/label overlay). Bars grow outward from a base
  // circle; a gradient tip dot rides each bar's end.
  function paintHalo(ctx) {
    var n = Math.max(2, barValues.length)
    var cx = width / 2
    var cy = height / 2
    var maxR = Math.min(width, height) / 2 - 2
    var base = maxR * 0.58
    var grad = ctx.createLinearGradient(cx, cy - maxR, cx, cy + maxR)
    grad.addColorStop(0, foreground)
    grad.addColorStop(0.5, foreground)
    grad.addColorStop(1, foreground)
    ctx.strokeStyle = grad
    ctx.lineCap = "round"
    for (var i = 0; i < n; i++) {
      var a = (i / n) * Math.PI * 2 - Math.PI / 2 + phase * 0.12
      var len = level(i) * (maxR - base)
      ctx.globalAlpha = 0.35 + 0.65 * level(i)
      ctx.lineWidth = Math.max(1.2, (2 * Math.PI * base) / n * 0.42)
      ctx.beginPath()
      ctx.moveTo(cx + Math.cos(a) * base, cy + Math.sin(a) * base)
      ctx.lineTo(cx + Math.cos(a) * (base + len), cy + Math.sin(a) * (base + len))
      ctx.stroke()
      if (len > maxR * 0.08) {
        ctx.beginPath()
        ctx.arc(cx + Math.cos(a) * (base + len), cy + Math.sin(a) * (base + len), ctx.lineWidth * 0.9, 0, Math.PI * 2)
        ctx.fillStyle = grad
        ctx.fill()
      }
    }
    ctx.globalAlpha = 0.45
    ctx.lineWidth = 1
    ctx.strokeStyle = foreground
    ctx.beginPath()
    ctx.arc(cx, cy, base, 0, Math.PI * 2)
    ctx.stroke()
    ctx.globalAlpha = 1.0
  }

  // Vinyl: a spinning record — groove rings, spectrum ticks riding the
  // rim, a rotating marker dot, and a label with a spindle hole.
  function paintVinyl(ctx) {
    var cx = width / 2
    var cy = height / 2
    var R = Math.min(width, height) / 2 - 4
    var n = barValues.length
    var bass = bassLevel()
    // Grooves.
    ctx.strokeStyle = foreground
    for (var gr = 0.40; gr < 0.92; gr += 0.10) {
      ctx.globalAlpha = 0.16
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.arc(cx, cy, R * gr, 0, Math.PI * 2)
      ctx.stroke()
    }
    // Rim spectrum ticks.
    var base = R * 0.92
    ctx.lineCap = "round"
    for (var i = 0; i < n; i++) {
      var a = (i / n) * Math.PI * 2 - Math.PI / 2 + phase * 0.25
      var len = slevel(i) * R * 0.20
      ctx.globalAlpha = 0.4 + 0.6 * slevel(i)
      ctx.lineWidth = Math.max(1.3, (2 * Math.PI * base) / n * 0.38)
      ctx.beginPath()
      ctx.moveTo(cx + Math.cos(a) * base, cy + Math.sin(a) * base)
      ctx.lineTo(cx + Math.cos(a) * (base + len), cy + Math.sin(a) * (base + len))
      ctx.stroke()
    }
    // Light sweep wedge opposite the marker.
    ctx.globalAlpha = 0.10
    ctx.fillStyle = foreground
    ctx.beginPath()
    ctx.moveTo(cx, cy)
    ctx.arc(cx, cy, R * 0.9, phase * 0.25 + 2.4, phase * 0.25 + 3.1)
    ctx.closePath()
    ctx.fill()
    // Label + spindle hole.
    ctx.globalAlpha = 0.92
    ctx.beginPath()
    ctx.arc(cx, cy, R * 0.30, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalCompositeOperation = "destination-out"
    ctx.beginPath()
    ctx.arc(cx, cy, Math.max(2, R * 0.045), 0, Math.PI * 2)
    ctx.fill()
    ctx.globalCompositeOperation = "source-over"
    // Tonearm: pivot top-right, needle rides the groove radius with bass.
    var pivX = cx + R * 1.02, pivY = cy - R * 1.02
    var grooveR = R * (0.88 - 0.10 * bass)
    var na = -0.9 + phase * 0.008
    var nx = cx + Math.cos(na) * grooveR
    var ny = cy + Math.sin(na) * grooveR
    ctx.globalAlpha = 0.85
    ctx.strokeStyle = foreground
    ctx.lineWidth = 1.6
    ctx.beginPath()
    ctx.moveTo(pivX, pivY)
    ctx.lineTo(nx, ny)
    ctx.stroke()
    ctx.beginPath()
    ctx.arc(pivX, pivY, 3.2, 0, Math.PI * 2)
    ctx.fillStyle = foreground
    ctx.fill()
    ctx.beginPath()
    ctx.arc(nx, ny, 2, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = 1.0
  }

  function paintPrism(ctx) {
    // Chromatic-split mirrored wave: three offset copies of the same
    // ribbon, additive-blended so overlaps flare where the music peaks.
    var n = Math.max(2, smt.length)
    var mid = height / 2
    var amp = (height / 2) - 2
    var shift = 1 + bassLevel() * 7
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.globalCompositeOperation = "lighter"
    var offs = [-shift, 0, shift]
    for (var o = 0; o < 3; o++) {
      var ox = offs[o]
      ctx.globalAlpha = o === 1 ? 0.85 : 0.4
      ctx.strokeStyle = foreground
      ctx.lineWidth = o === 1 ? 1.8 : 1.2
      ctx.beginPath()
      for (var i = 0; i < n; i++) {
        var x = 1 + (width - 2) * (i / (n - 1)) + ox
        var y = mid - amp * slevel(i) * 0.9
        if (i === 0) ctx.moveTo(x, y)
        else {
          var px = 1 + (width - 2) * ((i - 1) / (n - 1)) + ox
          var py = mid - amp * slevel(i - 1) * 0.9
          var xc = (px + x) / 2, yc = (py + y) / 2
          ctx.quadraticCurveTo(px, py, xc, yc)
        }
      }
      ctx.stroke()
      // Mirror copy below center.
      ctx.beginPath()
      for (var j = 0; j < n; j++) {
        var bx = 1 + (width - 2) * (j / (n - 1)) + ox
        var by = mid + amp * slevel(j) * 0.9
        if (j === 0) ctx.moveTo(bx, by)
        else {
          var qx = 1 + (width - 2) * ((j - 1) / (n - 1)) + ox
          var qy = mid + amp * slevel(j - 1) * 0.9
          ctx.quadraticCurveTo(qx, qy, (qx + bx) / 2, (qy + by) / 2)
        }
      }
      ctx.stroke()
    }
    ctx.globalCompositeOperation = "source-over"
    ctx.globalAlpha = 1.0
  }

  function paintWave(ctx) {
    var n = barCount
    var mid = height / 2
    var amp = (height / 2) - 1.5
    var top = [{ x: 1, y: mid }]
    for (var i = 0; i < n; i++) {
      var f = level(i)
      top.push({ x: 1 + (width - 2) * (i / (n - 1)), y: mid - amp * f })
    }
    top.push({ x: width - 1, y: mid })
    // Mirrored bottom half, traced back right-to-left.
    var bottom = []
    for (var j = top.length - 1; j >= 0; j--)
      bottom.push({ x: top[j].x, y: 2 * mid - top[j].y })

    ctx.beginPath()
    ctx.moveTo(top[0].x, top[0].y)
    for (var k = 1; k < top.length - 1; k++) {
      var xc = (top[k].x + top[k + 1].x) / 2
      var yc = (top[k].y + top[k + 1].y) / 2
      ctx.quadraticCurveTo(top[k].x, top[k].y, xc, yc)
    }
    ctx.lineTo(top[top.length - 1].x, top[top.length - 1].y)
    for (var m = 1; m < bottom.length - 1; m++) {
      var xb = (bottom[m].x + bottom[m + 1].x) / 2
      var yb = (bottom[m].y + bottom[m + 1].y) / 2
      ctx.quadraticCurveTo(bottom[m].x, bottom[m].y, xb, yb)
    }
    ctx.closePath()
    ctx.globalAlpha = 0.45
    ctx.fillStyle = foreground
    ctx.fill()
    ctx.globalAlpha = 1.0
    ctx.lineWidth = 1.6
    ctx.strokeStyle = foreground
    ctx.stroke()
  }

  // Classic mirrored bars.
  function paintBars(ctx) {
    var n = barCount
    var mid = height / 2
    var amp = (height / 2) - 1.5
    var slot = (width - 2) / n
    var bw = Math.max(1.5, slot * 0.55)
    ctx.fillStyle = foreground
    for (var i = 0; i < n; i++) {
      var h = Math.max(1, amp * level(i))
      var x = 1 + slot * i + (slot - bw) / 2
      ctx.globalAlpha = 0.9
      ctx.fillRect(x, mid - h, bw, h * 2)
    }
    ctx.globalAlpha = 1.0
  }

  // Bloom: a slow-turning flower whose petals stretch with the music.
  function paintBloom(ctx) {
    var cx = width / 2
    var cy = height / 2
    var maxR = Math.min(width, height) / 2 - 1
    var petals = 12
    ctx.fillStyle = foreground
    for (var i = 0; i < petals; i++) {
      var a = (i / petals) * Math.PI * 2 + phase * 0.12
      var f = level(i % barCount)
      var len = 2 + maxR * (0.35 + 0.65 * f)
      var wdt = 1.2 + 1.6 * f
      ctx.save()
      ctx.translate(cx, cy)
      ctx.rotate(a)
      ctx.scale(2.0, 1)
      ctx.globalAlpha = 0.30 + 0.60 * f
      ctx.beginPath()
      ctx.arc(len / 2, 0, len / 2, 0, Math.PI * 2)
      ctx.fill()
      ctx.restore()
    }
    // glowing heart breathing with the average
    ctx.globalAlpha = 0.85
    ctx.beginPath()
    ctx.arc(cx, cy, 1.6 + average() * 2.2, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = 1.0
  }

  // Segmented LED ladder, mirrored around the center line.
  function paintBlocks(ctx) {
    var n = barCount
    var mid = height / 2
    var amp = (height / 2) - 1.5
    var slot = (width - 2) / n
    var bw = Math.max(1.5, slot * 0.55)
    var segH = 2.4
    var gap = 1.1
    var segs = Math.max(1, Math.floor(amp / (segH + gap)))
    ctx.fillStyle = foreground
    for (var i = 0; i < n; i++) {
      var lit = Math.round(level(i) * segs)
      var x = 1 + slot * i + (slot - bw) / 2
      for (var s = 0; s < segs; s++) {
        if (s >= lit) break
        ctx.globalAlpha = 0.35 + 0.65 * (s / Math.max(1, segs - 1))
        var y0 = mid - (s + 1) * (segH + gap) + gap
        ctx.fillRect(x, y0, bw, segH)
        ctx.fillRect(x, 2 * mid - y0 - segH, bw, segH)
      }
    }
    ctx.globalAlpha = 1.0
  }

  // Dots: spring beads swinging both ways (ECG-like deviation) with
  // trails, halos, squash, kick pops. Silence settles to center.
  function paintDots(ctx) {
    // Bouncing beads on a baseline: spring physics per dot, ghosts trail.
    var n = barCount
    var base = height - 4
    var amp = height * 0.72
    if (!dotY || dotY.length !== n || !dotV || dotV.length !== n) {
      dotY = []
      dotV = []
      for (var z = 0; z < n; z++) { dotY.push(base); dotV.push(0) }
    }
    ctx.strokeStyle = foreground
    ctx.globalAlpha = 0.22
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.moveTo(1, base + 2)
    ctx.lineTo(width - 1, base + 2)
    ctx.stroke()
    ctx.fillStyle = foreground
    for (var i = 0; i < n; i++) {
      var f = slevel(i)
      var target = base - 2 - f * amp
      var v = dotV[i] + (target - dotY[i]) * 0.20
      v *= 0.74
      dotV[i] = v
      var y = dotY[i] + v
      dotY[i] = y
      var x = 1 + (width - 2) * (n === 1 ? 0.5 : (i / (n - 1)))
      var r = 1.3 + 2.4 * f
      // Ghost trail behind the motion.
      var ghosts = [2, 4]
      for (var g = 0; g < ghosts.length; g++) {
        var gy = y - v * ghosts[g]
        ctx.globalAlpha = 0.28 - g * 0.10
        ctx.beginPath()
        ctx.arc(x, gy, Math.max(0.6, r * (1 - g * 0.25)), 0, Math.PI * 2)
        ctx.fill()
      }
      ctx.globalAlpha = 0.55 + 0.45 * f
      ctx.beginPath()
      ctx.arc(x, y, r, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 1.0
  }

  function paintBlob(ctx) {
    var n = barCount
    var cx = width / 2
    var cy = height / 2
    var base = Math.max(2, Math.min(width, height) / 2 - 2.5)
    var pts = []
    var steps = 24
    for (var s = 0; s < steps; s++) {
      var a = (s / steps) * Math.PI * 2
      var bin = Math.floor(((s / steps) * n)) % n
      var wobble = level(bin) * base * 0.55
      // Calm musical breathing, never fully frozen.
      wobble += Math.sin(blobPhase + s * 1.3) * base * 0.06
      var r = base * 0.55 + wobble
      pts.push({ x: cx + Math.cos(a) * r * 1.6, y: cy + Math.sin(a) * r })
    }
    ctx.beginPath()
    ctx.moveTo((pts[0].x + pts[steps - 1].x) / 2, (pts[0].y + pts[steps - 1].y) / 2)
    for (var k = 0; k < steps; k++) {
      var p = pts[k]
      var q = pts[(k + 1) % steps]
      ctx.quadraticCurveTo(p.x, p.y, (p.x + q.x) / 2, (p.y + q.y) / 2)
    }
    ctx.closePath()
    ctx.globalAlpha = 0.4
    ctx.fillStyle = foreground
    ctx.fill()
    ctx.globalAlpha = 1.0
    ctx.lineWidth = 1.4
    ctx.strokeStyle = foreground
    ctx.stroke()
  }

  // Reactive particles: drift always, energize with the music.
  function paintParticles(ctx) {
    // Random particles bouncing and circling: free particles under
    // gravity that hop off the floor with energy from the band beneath
    // them, each also looping a small orbit whose speed follows its
    // band — a scattered swarm dancing in circles, never a starfield.
    var nb = Math.max(1, smt.length)
    var bass = bassLevel()
    var avg = savg()
    if (!particles || particles.length !== 70 || particles[0].band === undefined) {
      var seed = []
      for (var i = 0; i < 70; i++) {
        var h1 = Math.abs(Math.sin(i * 127.1) * 43758.5453) % 1
        var h2 = Math.abs(Math.sin(i * 311.7) * 12543.123) % 1
        seed.push({
          x: h1, y: 0.15 + h2 * 0.75,
          px: h1, py: 0.15 + h2 * 0.75,
          vx: (h1 - 0.5) * 0.004, vy: 0,
          band: Math.floor(h1 * nb), sz: 0.8 + h2 * 1.5, ph: h1 * 6.28,
          oa: h2 * 6.28, orr: 0.012 + h1 * 0.028, dx: -999, dy: -999
        })
      }
      particles = seed
    }
    var beat = bass > 0.55 && (phase - pulseLastBeat) > 0.35
    if (beat) pulseLastBeat = phase
    ctx.fillStyle = foreground
    ctx.strokeStyle = foreground
    ctx.lineCap = "round"
    for (var k = 0; k < particles.length; k++) {
      var p = particles[k]
      p.band = Math.min(nb - 1, Math.floor(p.x * nb))
      var f = slevel(p.band)
      p.px = p.x
      p.py = p.y
      // Gravity + air drag.
      p.vy += 0.0011
      p.vy *= 0.995
      p.vx *= 0.995
      // Beat impulse: a random subset jumps on each kick.
      if (beat) {
        var roll = Math.abs(Math.sin(k * 39.7 + Math.floor(phase * 10) * 17.3) * 24634.63) % 1
        if (roll < 0.35) p.vy -= 0.006 + f * 0.014 + roll * 0.006
      }
      p.x += p.vx
      p.y += p.vy
      // Floor bounce powered by the local band — loud band, big hop.
      if (p.y > 0.94) {
        p.y = 0.94
        var hop = 0.004 + f * 0.028 + avg * 0.004
        var hr = Math.abs(Math.sin(k * 91.7 + Math.floor(phase * 8) * 13.1) * 14358.2) % 1
        p.vy = -(hop * (0.7 + hr * 0.6))
        p.vx += (hr - 0.5) * 0.004
      }
      // Ceiling + walls.
      if (p.y < 0.05) { p.y = 0.05; p.vy = Math.abs(p.vy) * 0.6 }
      if (p.x < 0.02) { p.x = 0.02; p.vx = Math.abs(p.vx) * 0.8 }
      if (p.x > 0.98) { p.x = 0.98; p.vx = -Math.abs(p.vx) * 0.8 }
      // Circular looping on top of the bounce: orbit angle advances
      // faster when this particle's band is loud.
      p.oa += 0.015 + f * 0.085
      var px = (p.x + Math.cos(p.oa) * p.orr) * width
      var py = (p.y + Math.sin(p.oa) * p.orr * 0.7) * height
      var radius = p.sz * (0.75 + f * 0.7)
      // Short motion streak from the previous drawn position.
      if (p.dx > -900) {
        ctx.globalAlpha = 0.35
        ctx.lineWidth = Math.max(0.7, radius * 0.65)
        ctx.beginPath()
        ctx.moveTo(p.dx, p.dy)
        ctx.lineTo(px, py)
        ctx.stroke()
      }
      p.dx = px
      p.dy = py
      ctx.globalAlpha = Math.min(1, 0.35 + f * 0.75)
      ctx.beginPath()
      ctx.arc(px, py, radius, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 1.0
  }

  function paintPulse(ctx) {
    // Heartbeat pulse: a morphing core that thumps with the bass and
    // emits expanding, spectrum-wobbled wavefronts — energy visibly
    // radiating outward, echoing fainter as it travels.
    var cx = width / 2
    var cy = height / 2
    var maxR = Math.min(width, height) / 2 - 3
    var bass = bassLevel()
    var avg = savg()
    var env = pulseEnv || 0
    env += (bass - env) * (bass > env ? 0.65 : 0.12)
    pulseEnv = env
    if (!pulseRings) pulseRings = []
    if (bass > 0.45 && (phase - pulseLastBeat) > 0.4) {
      pulseLastBeat = phase
      pulseRings.push({ r: 0.16, a: 0.85 })
      if (pulseRings.length > 5) pulseRings.shift()
    }
    var nb = Math.max(1, smt.length)
    var rot = phase * 0.22
    function shapeR(theta, baseR) {
      var fx = ((theta - rot) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) / (Math.PI * 2)
      var f = slevel(Math.min(nb - 1, Math.floor(fx * nb)))
      return baseR * (1 + f * 0.38 * (0.5 + env))
    }
    function blobPath(baseR) {
      ctx.beginPath()
      var steps = 56
      for (var i = 0; i <= steps; i++) {
        var a = (i / steps) * Math.PI * 2
        var r = shapeR(a, baseR)
        var x = cx + Math.cos(a) * r * 2.1
        var y = cy + Math.sin(a) * r
        if (i === 0) ctx.moveTo(x, y)
        else ctx.lineTo(x, y)
      }
      ctx.closePath()
    }
    ctx.strokeStyle = foreground
    ctx.fillStyle = foreground
    ctx.lineJoin = "round"
    // Expanding wavefronts (oldest, faintest last).
    for (var ri = pulseRings.length - 1; ri >= 0; ri--) {
      var ring = pulseRings[ri]
      ring.r += 0.013 * (0.7 + avg * 1.7)
      ring.a *= 0.965
      if (ring.a < 0.03 || ring.r > 1.02) { pulseRings.splice(ri, 1); continue }
      ctx.globalAlpha = ring.a * 0.85
      ctx.lineWidth = 1.2 + (1 - ring.r) * 2.2
      blobPath(ring.r * maxR)
      ctx.stroke()
    }
    // Mid echo silhouette.
    var coreBase = maxR * (0.30 + env * 0.24)
    ctx.globalAlpha = 0.22
    ctx.lineWidth = 1.3
    blobPath(coreBase * 1.75)
    ctx.stroke()
    // Beating core.
    ctx.globalAlpha = 0.92
    blobPath(coreBase)
    ctx.fill()
    // Hot center.
    ctx.globalAlpha = 0.5
    ctx.beginPath()
    ctx.arc(cx, cy, coreBase * 0.38 * (0.8 + env * 0.5), 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = 1.0
  }

  function paintRadar(ctx) {
    var n = barCount
    var cx = width / 2
    var cy = height / 2
    var maxR = Math.min(width, height) / 2 - 1
    var inner = 2.5
    ctx.strokeStyle = foreground
    ctx.lineWidth = 1.2
    ctx.lineCap = "round"
    for (var i = 0; i < n; i++) {
      var a = (i / n) * Math.PI * 2 - Math.PI / 2 + phase * 0.15
      var r1 = inner
      var r2 = inner + (maxR - inner) * level(i)
      ctx.globalAlpha = 0.35 + 0.65 * level(i)
      ctx.beginPath()
      // Elliptical squash so it fits the wide strip.
      ctx.moveTo(cx + Math.cos(a) * r1 * 2.2, cy + Math.sin(a) * r1)
      ctx.lineTo(cx + Math.cos(a) * r2 * 2.2, cy + Math.sin(a) * r2)
      ctx.stroke()
    }
    ctx.globalAlpha = 0.5
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.arc(cx, cy, inner, 0, Math.PI * 2)
    ctx.stroke()
    ctx.globalAlpha = 1.0
  }

  // Tide: two ribbons morphing with music; kick spring shoves sideways.
  function paintTide(ctx) {
    // Layered ocean swells: three ribbons at different depths/speeds,
    // heights driven by low/mid/high energy, crest line bright.
    var mid = height / 2
    var amp = (height / 2) - 2
    var low = (slevel(0) + slevel(1) + slevel(2)) / 3
    var midE = 0
    var highE = 0
    var nb = Math.max(1, smt.length)
    for (var b = 0; b < nb; b++) {
      if (b < nb * 0.5) midE += smt[b]
      else highE += smt[b]
    }
    midE /= Math.max(1, Math.floor(nb * 0.5))
    highE /= Math.max(1, nb - Math.floor(nb * 0.5))
    var bands = [low, midE, highE]
    var recoil = typeof tideRD === "number" ? tideRD : 0
    ctx.lineJoin = "round"
    for (var L = 2; L >= 0; L--) {
      var baseY = mid + (L - 1) * amp * 0.38
      var speed = 1.1 + L * 0.55
      var energy = bands[L]
      var yOf = function(x) {
        var fx = Math.max(0, Math.min(1, x / width))
        var bi = Math.floor(fx * nb)
        var f = fx < 0.5 ? energy : slevel(Math.min(nb - 1, bi))
        var swell = Math.sin(x * 0.045 + phase * speed + L * 1.9) * (2 + L * 1.6) * (0.4 + energy)
        var lift = f * amp * 0.22
        return baseY - lift + swell + recoil * (L + 1) * 1.5
      }
      ctx.beginPath()
      ctx.moveTo(0, yOf(0))
      for (var x = 4; x <= width; x += 4) ctx.lineTo(x, yOf(x))
      ctx.lineTo(width, height)
      ctx.lineTo(0, height)
      ctx.closePath()
      ctx.globalAlpha = L === 0 ? 0.34 : (L === 1 ? 0.20 : 0.12)
      ctx.fillStyle = foreground
      ctx.fill()
      if (L === 0) {
        ctx.globalAlpha = 0.9
        ctx.strokeStyle = foreground
        ctx.lineWidth = 1.6
        ctx.beginPath()
        ctx.moveTo(0, yOf(0))
        for (var x2 = 4; x2 <= width; x2 += 4) ctx.lineTo(x2, yOf(x2))
        ctx.stroke()
      }
    }
    ctx.globalAlpha = 1.0
  }

  function paintStars(ctx) {
    var avg = average()
    var flash = starFlash || 0
    var count = 36
    if (!starPos || starPos.length !== count || !starAge || starAge.length !== count) {
      starPos = []
      starAge = []
      for (var z = 0; z < count; z++) {
        starPos.push({ x: Math.random(), y: Math.random() })
        starAge.push(Math.random())
      }
    }
    // Fresh kicks read flash > 0.9 for a frame or two.
    if (flash > 0.9) {
      for (var q = 0; q < 5; q++) {
        var idx = Math.floor(Math.random() * count)
        starPos[idx] = { x: Math.random(), y: Math.random() }
        starAge[idx] = 0
      }
    }
    var sparkles = 0
    ctx.fillStyle = foreground
    ctx.strokeStyle = foreground
    for (var i = 0; i < count; i++) {
      starAge[i] += 0.008 + avg * 0.02 + flash * 0.03
      if (starAge[i] >= 1) {
        starPos[i] = { x: Math.random(), y: Math.random() }
        starAge[i] = 0
      }
      var fade = Math.sin(Math.min(1, starAge[i]) * Math.PI)
      var x = 1 + starPos[i].x * (width - 2)
      var y = 1 + starPos[i].y * (height - 2)
      var tw = Math.abs(Math.sin(phase * (0.8 + avg * 2.5 + flash * 3.0) + i * 2.39996))
      var f = level(i % barCount)
      var a = (0.15 + 0.75 * tw * (0.35 + 0.65 * Math.max(avg, f)) + flash * 0.45) * (0.15 + 0.85 * fade)
      var r = 0.7 + 1.1 * tw * (0.4 + 0.6 * f) + flash * 1.2 * (0.5 + f)
      ctx.globalAlpha = Math.min(1, a)
      ctx.beginPath()
      ctx.arc(x, y, r, 0, Math.PI * 2)
      ctx.fill()
      // Crosses ignite on kicks through warm stars (capped at 8).
      if (flash > 0.35 && f > 0.30 && sparkles < 8) {
        sparkles++
        var s = r + 1.5 + flash * 2
        ctx.globalAlpha = Math.min(1, a + 0.2)
        ctx.lineWidth = 1
        ctx.beginPath()
        ctx.moveTo(x - s, y); ctx.lineTo(x + s, y)
        ctx.moveTo(x, y - s); ctx.lineTo(x, y + s)
        ctx.stroke()
      }
    }
    ctx.globalAlpha = 1.0
  }

  // Helix: flowing DNA strand — smooth rails, beaded rungs at crossings;
  // twist + beads pump with the music.
  function paintHelix(ctx) {
    // DNA double helix: counter-rotating strands, rungs at crossings,
    // front strand beads larger/brighter than the back strand.
    var mid = height / 2
    var avg = savg()
    var bass = bassLevel()
    var amp = Math.max(2.5, (height / 2) - 3) * (0.55 + 0.45 * Math.max(avg, bass))
    var step = 5
    ctx.strokeStyle = foreground
    ctx.fillStyle = foreground
    ctx.lineCap = "round"
    var top = []
    var bot = []
    for (var x = 2; x <= width - 2; x += step) {
      var sn = Math.sin(x * 0.20 + helixTwist)
      top.push({ x: x, y: mid + sn * amp, s: sn })
      bot.push({ x: x, y: mid - sn * amp, s: sn })
    }
    var n = top.length
    if (n < 2) return
    // Backbones.
    ctx.lineWidth = 1.2
    for (var R = 0; R < 2; R++) {
      var pts = (R === 0) ? top : bot
      ctx.globalAlpha = 0.35 + 0.25 * avg
      ctx.beginPath()
      ctx.moveTo(pts[0].x, pts[0].y)
      for (var k = 1; k < n - 1; k++) {
        var xc = (pts[k].x + pts[k + 1].x) / 2
        var yc = (pts[k].y + pts[k + 1].y) / 2
        ctx.quadraticCurveTo(pts[k].x, pts[k].y, xc, yc)
      }
      ctx.lineTo(pts[n - 1].x, pts[n - 1].y)
      ctx.stroke()
    }
    // Rungs only near crossings, beads shaded by depth.
    for (var i = 0; i < n; i++) {
      var f = slevel(Math.floor((top[i].x / width) * barCount) % barCount)
      var si = top[i].s
      var cross = 1 - Math.abs(si)
      if (cross > 0.45) {
        ctx.globalAlpha = cross * (0.25 + 0.5 * f)
        ctx.lineWidth = 1.1
        ctx.beginPath()
        ctx.moveTo(top[i].x, top[i].y)
        ctx.lineTo(bot[i].x, bot[i].y)
        ctx.stroke()
      }
      var frontTop = si >= 0
      var r = 1.1 + 1.6 * f + bass * 0.8
      ctx.globalAlpha = frontTop ? 0.95 : 0.40
      ctx.beginPath()
      ctx.arc(top[i].x, top[i].y, frontTop ? r : Math.max(0.7, r * 0.62), 0, Math.PI * 2)
      ctx.fill()
      ctx.globalAlpha = frontTop ? 0.40 : 0.95
      ctx.beginPath()
      ctx.arc(bot[i].x, bot[i].y, frontTop ? Math.max(0.7, r * 0.62) : r, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 1.0
  }

  function paintAurora(ctx) {
    // Borealis curtains: vertical light rays hanging from a wavy top
    // edge to a glowing lower edge, drifting sideways — a band of
    // light in the upper sky, never a filled surface.
    var avg = savg()
    var bass = bassLevel()
    var nb = Math.max(1, smt.length)
    var tr = 0
    for (var bb = 6; bb < nb; bb++) tr += smt[bb]
    tr /= Math.max(1, nb - 6)
    var energy = Math.max(avg, bass * 0.8)
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    for (var L = 0; L < 2; L++) {
      var topBase = height * (L === 0 ? 0.10 : 0.20)
      var botBase = height * (L === 0 ? 0.52 : 0.38) + energy * height * 0.12
      var drift = phase * (L === 0 ? 0.55 : 1.15) + L * 2.7
      var topY = function(x) {
        return topBase + Math.sin(x * 0.018 + drift) * 5 + Math.sin(x * 0.041 - drift * 0.7) * 2.5
      }
      var botY = function(x) {
        var fx = Math.max(0, Math.min(1, x / width))
        var f = slevel(Math.min(nb - 1, Math.floor(fx * nb)))
        return botBase + Math.sin(x * 0.030 - phase * (L === 0 ? 1.1 : 1.8) + L) * height * 0.045 * (0.5 + tr)
          + f * height * 0.10
      }
      // Bind the curtain with a faint fill between its edges.
      ctx.fillStyle = foreground
      ctx.beginPath()
      ctx.moveTo(0, topY(0))
      for (var xf = 4; xf <= width; xf += 4) ctx.lineTo(xf, topY(xf))
      for (var xb = width; xb >= 0; xb -= 4) ctx.lineTo(xb, botY(xb))
      ctx.closePath()
      ctx.globalAlpha = (L === 0 ? 0.07 : 0.05) + energy * 0.05
      ctx.fill()
      // Vertical rays: brightness follows treble + a shimmering wave.
      ctx.strokeStyle = foreground
      for (var x = 2; x < width - 1; x += 3) {
        var fx2 = x / width
        var treble = slevel(Math.min(nb - 1, Math.floor((0.35 + 0.65 * fx2) * nb)))
        var shimmer = 0.55 + 0.45 * Math.sin(x * 0.13 + phase * 2.4 + L * 1.9)
        var inten = (0.18 + 0.82 * treble) * shimmer
        ctx.globalAlpha = Math.min(1, inten * (L === 0 ? 0.55 : 0.35))
        ctx.lineWidth = L === 0 ? 1.6 : 1.2
        ctx.beginPath()
        ctx.moveTo(x, topY(x))
        ctx.lineTo(x, botY(x))
        ctx.stroke()
      }
      // Glowing lower edge.
      ctx.globalAlpha = (L === 0 ? 0.75 : 0.4) * (0.55 + 0.45 * energy)
      ctx.lineWidth = L === 0 ? 1.7 : 1.2
      ctx.beginPath()
      ctx.moveTo(0, botY(0))
      for (var xe = 4; xe <= width; xe += 4) ctx.lineTo(xe, botY(xe))
      ctx.stroke()
    }
    ctx.globalAlpha = 1.0
  }

  function paintLightning(ctx) {
    // One persistent bolt per strike: geometry is seeded and stable
    // between strikes (points follow the smoothed spectrum), a bright
    // surge travels along it, and forks are seeded at the hottest bin.
    var avg = savg()
    var bass = bassLevel()
    var flash = lightFlash || 0
    var mid = height / 2
    var amp = Math.max(2, (height / 2) - 2.5)
    var energy = Math.max(avg, bass)
    function hash01(n) {
      var v = Math.sin(n * 127.1 + 311.7) * 43758.5453
      return v - Math.floor(v)
    }
    // Roll a new strike occasionally (and on strong kicks).
    if (!lightModeLeft || lightModeLeft <= 0 || flash > 0.85) {
      var onKick = flash > 0.85
      lightSeed = 1 + Math.floor(hash01(phase * 13.7 + (lightSeed || 1)) * 100000)
      lightMode = hash01(lightSeed * 3.1) < 0.28 ? 2 : 0
      lightFlow = hash01(lightSeed * 7.3) < 0.5 ? 1 : -1
      lightTilt = (hash01(lightSeed * 5.7) - 0.5) * 0.14
      lightModeLeft = onKick ? 10 : 16 + Math.floor(hash01(lightSeed * 9.3) * 22)
    }
    lightModeLeft--
    var straight = (lightMode === 2)
    var n = Math.max(2, smt.length)
    var jx = [], jy = [], jf = []
    for (var i = 0; i < n; i++) {
      var f = slevel(i)
      var x = 1 + (width - 2) * (n === 1 ? 0.5 : (i / (n - 1)))
      var y
      if (straight) {
        y = mid + (x - width / 2) * lightTilt - (f - avg) * amp * 0.45
          + (hash01(lightSeed * 31 + i) - 0.5) * 1.2
      } else {
        y = mid - (f - avg) * amp * 1.45
          + (hash01(lightSeed * 31 + i) - 0.5) * (1.2 + energy * 2.2)
      }
      y = Math.max(1.5, Math.min(height - 1.5, y))
      jx.push(x); jy.push(y); jf.push(f)
    }
    ctx.strokeStyle = foreground
    ctx.fillStyle = foreground
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    // Soft glow wash.
    ctx.globalAlpha = 0.05 + 0.06 * energy + flash * 0.22
    ctx.lineWidth = 3 + flash * 2
    ctx.beginPath()
    ctx.moveTo(jx[0], jy[0])
    for (var w = 1; w < n; w++) ctx.lineTo(jx[w], jy[w])
    ctx.stroke()
    // Core segments, brightened by a surge travelling along the bolt.
    var surgePos = ((phase * (1.4 + flash * 3.0)) % 1) * (n - 1)
    if (lightFlow < 0) surgePos = (n - 1) - surgePos
    for (var si = 0; si < n - 1; si++) {
      var d = Math.abs(si + 0.5 - surgePos)
      var surge = Math.exp(-(d * d) / 6)
      var segA = Math.min(1, 0.16 + 0.38 * energy + flash * 0.35 + surge * (0.35 + flash * 0.5))
      ctx.globalAlpha = segA
      ctx.lineWidth = 1.1 + surge * 0.9 + jf[si] * 0.5
      ctx.beginPath()
      ctx.moveTo(jx[si], jy[si])
      ctx.lineTo(jx[si + 1], jy[si + 1])
      ctx.stroke()
    }
    // One seeded fork at the hottest bin, thinning as the strike fades.
    if (flash > 0.18) {
      var hot = 0
      for (var hb = 1; hb < n; hb++) if (jf[hb] > jf[hot]) hot = hb
      var hf = jf[hot]
      var dir = jy[hot] >= mid ? 1 : -1
      var px = jx[hot], py = jy[hot]
      ctx.globalAlpha = Math.min(0.85, flash * (0.35 + hf * 0.6))
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(px, py)
      for (var k = 1; k <= 3; k++) {
        px += (hash01(lightSeed * 17 + k * 3) - 0.5) * 9
        py += dir * (3 + hash01(lightSeed * 23 + k) * 4 + hf * 2)
        py = Math.max(1.5, Math.min(height - 1.5, py))
        ctx.lineTo(px, py)
      }
      ctx.stroke()
    }
    ctx.globalAlpha = 1.0
  }

  function paintKaleido(ctx) {
    // Six-fold mirrored petals: brightness mirrors within each wedge,
    // the whole mandala slowly rotates and breathes with the music.
    var cx = width / 2
    var cy = height / 2
    var maxR = Math.min(width, height) / 2 - 3
    var avg = savg()
    var nb = Math.max(6, smt.length)
    var rot = phase * 0.18
    ctx.strokeStyle = foreground
    ctx.fillStyle = foreground
    ctx.lineCap = "round"
    // Inner hexagon counter-rotating.
    ctx.globalAlpha = 0.5
    ctx.lineWidth = 1.2
    ctx.beginPath()
    for (var h = 0; h < 6; h++) {
      var ha = rot * -0.6 + h * Math.PI / 3
      var hx = cx + Math.cos(ha) * maxR * 0.24 * (0.8 + avg * 0.4)
      var hy = cy + Math.sin(ha) * maxR * 0.24 * (0.8 + avg * 0.4)
      if (h === 0) ctx.moveTo(hx, hy)
      else ctx.lineTo(hx, hy)
    }
    ctx.closePath()
    ctx.stroke()
    var per = 6
    var total = 36
    for (var i = 0; i < total; i++) {
      var seg = Math.floor(i / per)
      var j = i % per
      var jj = j <= 2 ? j : (5 - j)
      var idx = Math.min(nb - 1, Math.floor(((seg * 3 + jj) / 18) * nb))
      var f = slevel(idx)
      var a = rot + (i / total) * Math.PI * 2
      var r0 = maxR * 0.26
      var r1 = r0 + f * maxR * 0.68
      ctx.globalAlpha = 0.3 + 0.65 * f
      ctx.lineWidth = Math.max(1.2, maxR * 0.05 * (0.5 + f))
      ctx.beginPath()
      ctx.moveTo(cx + Math.cos(a) * r0, cy + Math.sin(a) * r0)
      ctx.lineTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1)
      ctx.stroke()
      if (f > 0.15) {
        ctx.beginPath()
        ctx.arc(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1, 1.4 + f * 1.6, 0, Math.PI * 2)
        ctx.fill()
      }
    }
    // Core.
    ctx.globalAlpha = 0.95
    ctx.beginPath()
    ctx.arc(cx, cy, 2 + avg * 2.4, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = 1.0
  }

  function paintWaveform(ctx) {
    var hist = specHist || []
    var cols = hist.length
    if (cols < 2) return
    var n = barCount
    var cw = 2
    var ch = height / n
    var sfl = specFlash || 0
    var ceil = Math.max(1.5, specMax || 0)
    // Only music-hot cells draw: silence empties, drops fill.
    ctx.fillStyle = foreground
    for (var c = 0; c < cols; c++) {
      var snap = hist[c] || []
      var fresh = c / (cols - 1)
      var x = width - (cols - c) * cw
      for (var b = 0; b < n; b++) {
        var raw = Math.pow(Math.min(1, (snap[b] || 0) / barMax), 0.8)
        if (raw <= 0.18) continue
        var f = Math.pow(Math.min(1, (snap[b] || 0) / ceil), 0.8)
        ctx.globalAlpha = Math.min(1, (0.20 + 0.40 * f * (0.6 + 0.4 * fresh)) * (1 + sfl * 0.25))
        ctx.fillRect(x, height - (b + 1) * ch, cw - 0.5, ch - 0.4)
      }
    }
    ctx.globalAlpha = 1.0
  }

  // Bouncy balls: independent elastic motion with beat-driven impulses.
  function paintCascade(ctx) {
    // Waterfall spectrogram: time flows right-to-left, frequency vertical.
    var hist = specHist || []
    if (hist.length < 2) { paintWave(ctx); return }
    var maxCols = 42
    var rows = 18
    var nb = Math.max(1, smt.length)
    var cw = Math.max(2, width / maxCols)
    var ch = height / rows
    ctx.fillStyle = foreground
    for (var c = 0; c < hist.length; c++) {
      var snap = hist[c]
      var x = width - (hist.length - c) * cw
      if (x < -cw) continue
      for (var r = 0; r < rows; r++) {
        var f = snap[Math.min(nb - 1, Math.floor((rows - 1 - r) * nb / rows))] || 0
        if (f < 0.05) continue
        ctx.globalAlpha = Math.min(1, f * 1.15)
        ctx.fillRect(x, r * ch + 0.5, Math.max(1, cw - 1), Math.max(1, ch - 1))
      }
    }
    ctx.globalAlpha = 1.0
  }

  function paintEcg(ctx) {
    // Monitor trace: smoothed spectrum line with a glow pass, width and
    // brightness tapering with age behind the sweeping head, faint grid.
    var mid = height / 2
    var amp = Math.max(2, (height / 2) - 2)
    var avg = savg()
    var W = Math.max(8, width - 2)
    var head = (((ecgHead % 1) + 1) % 1) * W + 1
    var vmax = Math.max(1, smt.length)
    function yRaw(x) {
      var f = slevel(Math.floor(((Math.max(1, Math.min(width - 1, x)) - 1) / W) * vmax) % vmax)
      var y = mid - (f - avg) * amp * 1.7
      return Math.max(1.5, Math.min(height - 1.5, y))
    }
    function yAt(x) {
      return (yRaw(x - 2) + yRaw(x) * 2 + yRaw(x + 2)) * 0.25
    }
    ctx.strokeStyle = foreground
    ctx.fillStyle = foreground
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    // Faint grid: center line + vertical ticks.
    ctx.globalAlpha = 0.16
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.moveTo(1, mid)
    ctx.lineTo(width - 1, mid)
    ctx.stroke()
    ctx.globalAlpha = 0.07
    ctx.beginPath()
    for (var gv = 1; gv < 6; gv++) {
      var gx = 1 + (W * gv) / 6
      ctx.moveTo(gx, 2)
      ctx.lineTo(gx, height - 2)
    }
    ctx.stroke()
    // Trace segments collected once, drawn glow then core.
    var xs = [], ys = [], ages = []
    var prevX = -1, prevY = 0
    for (var x = 1; x <= width - 1; x += 2) {
      var age = (((head - x) % W) + W) % W
      if (age > W - 14) { prevX = -1; continue }
      var y = yAt(x)
      if (prevX >= 0) {
        xs.push(prevX); ys.push(prevY); ages.push(1 - age / W)
        xs.push(x); ys.push(y); ages.push(1 - age / W)
      }
      prevX = x
      prevY = y
    }
    // Glow pass.
    for (var gi = 0; gi < xs.length - 1; gi += 2) {
      ctx.globalAlpha = 0.14 * ages[gi]
      ctx.lineWidth = 4
      ctx.beginPath()
      ctx.moveTo(xs[gi], ys[gi])
      ctx.lineTo(xs[gi + 1], ys[gi + 1])
      ctx.stroke()
    }
    // Core pass, tapering width with age.
    for (var ci = 0; ci < xs.length - 1; ci += 2) {
      ctx.globalAlpha = 0.25 + 0.75 * ages[ci]
      ctx.lineWidth = 1 + ages[ci]
      ctx.beginPath()
      ctx.moveTo(xs[ci], ys[ci])
      ctx.lineTo(xs[ci + 1], ys[ci + 1])
      ctx.stroke()
    }
    // Head: halo + bright dot riding the trace.
    var hy = yAt(Math.round(head))
    var energy = Math.max(avg, bassLevel())
    ctx.globalAlpha = 0.16 + energy * 0.15
    ctx.beginPath()
    ctx.arc(head, hy, 4 + energy * 3, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = Math.min(1, 0.65 + energy * 0.45)
    ctx.beginPath()
    ctx.arc(head, hy, 1.5 + energy * 1.4, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = 1.0
  }
  // Vortex: elliptical rings rushing outward from the center, their
  // radius wobbled by the spectrum — a tunnel pulling toward the beat.
  function paintPlinko(ctx) {
    // Deterministic plinko: balls emit from band columns in a fixed
    // cycle, fall through the peg lattice deflecting by peg side, and
    // light the bin they land in. No randomness — every path is a
    // function of column, beat and spectrum.
    var cols = 13
    var rows = 5
    var nb = Math.max(1, smt.length)
    var avg = savg()
    var bass = bassLevel()
    if (!plinkoBalls || plinkoBalls.length === 0 || plinkoBalls[0].seeded === undefined) {
      var seed = []
      for (var i = 0; i < 40; i++) {
        var emitCol = (i * 7) % cols
        var yy = (i % 10) / 10 * 0.8 + 0.02
        var rr = 0
        for (var ry = 0; ry < rows; ry++) {
          var rowY0 = 0.10 + (0.88 - 0.10) * (0.18 + ry * 0.16)
          if (yy >= rowY0) rr = ry + 1
        }
        seed.push({ x: (emitCol + 0.5) / cols, y: yy, vx: 0, vy: 0.002, row: rr, id: i, seeded: 1 })
      }
      plinkoBalls = seed
    }
    if (!plinkoBins || plinkoBins.length !== cols) {
      plinkoBins = []
      for (var b0 = 0; b0 < cols; b0++) plinkoBins.push(0)
    }
    var topY = height * 0.10
    var botY = height * 0.88
    // Pegs.
    ctx.fillStyle = foreground
    for (var r = 0; r < rows; r++) {
      var py = topY + (botY - topY) * (0.18 + r * 0.16)
      var off = (r % 2 === 0) ? 0 : (width / cols) * 0.5
      var fRow = slevel(Math.min(nb - 1, Math.floor(r * nb / rows)))
      for (var c = 0; c < cols; c++) {
        var px0 = ((c + 0.5) / cols) * width + off
        if (px0 > width - 3) continue
        ctx.globalAlpha = 0.25 + fRow * 0.65
        ctx.beginPath()
        ctx.arc(px0, py, 1.6 + fRow * 1.6, 0, Math.PI * 2)
        ctx.fill()
      }
    }
    // Floor bins.
    var binW = width / cols
    for (var b = 0; b < cols; b++) {
      plinkoBins[b] *= 0.96
      var bf = slevel(Math.min(nb - 1, Math.floor(b * nb / cols)))
      var glow = Math.min(1, plinkoBins[b] + bf * 0.45)
      ctx.globalAlpha = 0.10 + glow * 0.55
      ctx.fillRect(b * binW + 1, height * 0.93, binW - 2, 2 + glow * 4)
    }
    ctx.globalAlpha = 1.0
    ctx.strokeStyle = foreground
    for (var k = 0; k < plinkoBalls.length; k++) {
      var ball = plinkoBalls[k]
      ball.vy += 0.0011 + avg * 0.0005
      ball.vy = Math.min(ball.vy, 0.012)
      ball.x += ball.vx
      ball.y += ball.vy / Math.max(1, height) * 2.2
      var nx = ball.row + 1
      if (nx <= rows) {
        var rowY = 0.10 + (0.88 - 0.10) * (0.18 + (nx - 1) * 0.16)
        if (ball.y >= rowY) {
          var off2 = ((nx - 1) % 2 === 0) ? 0 : 0.5 / cols
          var pegX = (Math.floor(ball.x * cols) + 0.5) / cols + off2
          var dir = ball.x < pegX ? -1 : 1
          ball.vx = dir * 0.005
          ball.vy *= 0.35
          ball.row = nx
        }
      }
      if (ball.y >= 0.93) {
        var bin = Math.max(0, Math.min(cols - 1, Math.floor(ball.x * cols)))
        plinkoBins[bin] = Math.min(1.4, plinkoBins[bin] + 0.55)
        var cyc = Math.floor(phase * 2) + ball.id * 7
        ball.x = (((cyc % cols) + cols) % cols + 0.5) / cols
        ball.y = 0.02
        ball.vx = 0
        ball.vy = 0.001
        ball.row = 0
        continue
      }
      if (ball.x < 0.015) { ball.x = 0.015; ball.vx = Math.abs(ball.vx) }
      if (ball.x > 0.985) { ball.x = 0.985; ball.vx = -Math.abs(ball.vx) }
      var bx = ball.x * width
      var by = ball.y * height
      ctx.globalAlpha = 0.45
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(bx - ball.vx * width * 3, by - ball.vy * height * 3)
      ctx.lineTo(bx, by)
      ctx.stroke()
      ctx.globalAlpha = 0.95
      ctx.beginPath()
      ctx.arc(bx, by, 2.1, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 1.0
  }

  function paintFormation(ctx) {
    // Formation dance: a strict grid of performers. Each column jumps
    // by its own band's level, the grid breathes/contracts with the
    // average energy, and a beat wave travels column to column.
    // Fully deterministic — motion is a direct readout of the spectrum.
    var cols = 14
    var rows = 3
    var nb = Math.max(1, smt.length)
    var avg = savg()
    var bass = bassLevel()
    if (!formationList || formationList.length !== cols * rows) {
      var seed = []
      for (var r0 = 0; r0 < rows; r0++) {
        for (var c0 = 0; c0 < cols; c0++) {
          var hy0 = 0.30 + r0 * 0.22
          seed.push({ col: c0, row: r0, x: (c0 + 0.5) / cols, y: hy0, py: hy0, vy: 0 })
        }
      }
      formationList = seed
    }
    var beatPos = (phase * 0.55) % 1.3 - 0.15
    var contract = 0.80 + avg * 0.28
    ctx.fillStyle = foreground
    ctx.strokeStyle = foreground
    // Faint row threads through each line of dancers.
    for (var rr2 = 0; rr2 < rows; rr2++) {
      ctx.globalAlpha = 0.10
      ctx.lineWidth = 1
      ctx.beginPath()
      for (var ci = 0; ci < cols; ci++) {
        var pt = formationList[rr2 * cols + ci]
        var pxp = (0.5 + (pt.x - 0.5) * contract) * width
        var pyp = pt.y * height
        if (ci === 0) ctx.moveTo(pxp, pyp)
        else ctx.lineTo(pxp, pyp)
      }
      ctx.stroke()
    }
    for (var k = 0; k < formationList.length; k++) {
      var p = formationList[k]
      var f = slevel(Math.min(nb - 1, Math.floor(p.col * nb / cols)))
      if (p.row === 1) f = Math.max(f, avg)
      if (p.row === 2) f = Math.max(f * 0.8, bass * (p.col < cols / 3 ? 1 : 0.4))
      var homeY = 0.30 + p.row * 0.22
      var dBeat = (p.col + 0.5) / cols - beatPos
      var beatLift = Math.exp(-(dBeat * dBeat) / 0.015) * bass * 0.09
      var target = homeY - f * 0.16 - beatLift
      p.vy += (target - p.y) * 0.22
      p.vy *= 0.72
      p.py = p.y
      p.y += p.vy
      var sway = Math.sin(phase * 2.1 + p.col * 0.7 + p.row * 1.9) * 0.0035 * (0.5 + f * 2)
      var px = (0.5 + ((p.col + 0.5) / cols + sway - 0.5) * contract) * width
      var py = p.y * height
      var radius = (1.1 + f * 2.6) * (0.8 + p.row * 0.28)
      ctx.globalAlpha = 0.16 + f * 0.2
      ctx.beginPath()
      ctx.arc(px, p.py * height, Math.max(0.5, radius * 0.7), 0, Math.PI * 2)
      ctx.fill()
      ctx.globalAlpha = Math.min(1, 0.35 + f * 0.75)
      ctx.beginPath()
      ctx.arc(px, py, radius, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 1.0
  }

  function paintPendulum(ctx) {
    var n = 24
    var nb = Math.max(1, smt.length)
    var topY = height * 0.16
    var len = height * 0.52
    ctx.strokeStyle = foreground
    ctx.fillStyle = foreground
    for (var i = 0; i < n; i++) {
      var f = slevel(Math.min(nb - 1, Math.floor(i * nb / n)))
      var ax = 1 + (width - 2) * (i + 0.5) / n
      var swing = Math.sin(phase * 2.2 + i * 0.42) * (0.25 + f * 0.75)
      var bx = ax + Math.sin(swing) * len * 0.55
      var by = topY + Math.cos(swing) * len
      ctx.globalAlpha = 0.20
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(ax, topY)
      ctx.lineTo(bx, by)
      ctx.stroke()
      ctx.globalAlpha = 0.35 + f * 0.65
      ctx.beginPath()
      ctx.arc(bx, by, 1.3 + f * 2.4, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 1.0
  }

  // Spiral: dots riding a rotating logarithmic spiral, radius pulsing
  // with the spectrum — a galaxy arm made of sound.
  function paintSpiral(ctx) {
    var cx = width / 2
    var cy = height / 2
    var maxR = Math.min(width, height) / 2 - 3
    var nb = Math.max(1, smt.length)
    var avg = savg()
    var arms = 2
    var per = 46
    var rot = phase * 0.35
    ctx.fillStyle = foreground
    ctx.strokeStyle = foreground
    // Faint spiral guide.
    ctx.globalAlpha = 0.12
    ctx.lineWidth = 1
    for (var a2 = 0; a2 < arms; a2++) {
      ctx.beginPath()
      for (var gi = 0; gi <= per; gi++) {
        var gt = gi / per
        var ga = rot + a2 * Math.PI + gt * 5.2
        var gr = maxR * 0.12 * Math.pow(1.0 + gt * 5.5, 0.72) * (0.85 + avg * 0.3)
        var gx = cx + Math.cos(ga) * gr * 2.0
        var gy = cy + Math.sin(ga) * gr
        if (gi === 0) ctx.moveTo(gx, gy)
        else ctx.lineTo(gx, gy)
      }
      ctx.stroke()
    }
    for (var i = 0; i < per * arms; i++) {
      var arm = Math.floor(i / per)
      var t = (i % per) / per
      var ang = rot + arm * Math.PI + t * 5.2
      var f = slevel(Math.min(nb - 1, Math.floor(t * nb)))
      var rad = maxR * 0.12 * Math.pow(1.0 + t * 5.5, 0.72) * (0.8 + f * 0.45)
      var x = cx + Math.cos(ang) * rad * 2.0
      var y = cy + Math.sin(ang) * rad
      ctx.globalAlpha = 0.25 + f * 0.75
      ctx.beginPath()
      ctx.arc(x, y, 0.8 + f * 2.2, 0, Math.PI * 2)
      ctx.fill()
    }
    ctx.globalAlpha = 0.9
    ctx.beginPath()
    ctx.arc(cx, cy, 1.8 + avg * 2.4, 0, Math.PI * 2)
    ctx.fill()
    ctx.globalAlpha = 1.0
  }

}
