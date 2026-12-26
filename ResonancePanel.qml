import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Resonance standalone panel: a small summoned card (SUPER+CTRL+M) with a
// large cava spectrum header and three tabs — Now Playing (any MPRIS app),
// Radio (cliamp stations, favorites, search) and Settings (visual style,
// sensitivity, fps, player picker). Shares cava.conf, Visualizer.qml and
// mystaryo.media.json with the old bar widget (MediaWidget.qml, unused).
Item {
  id: root

  property bool opened: false
  property int tabIndex: 0 // 0 = now playing, 1 = radio, 2 = settings
  property int radioSection: 0 // 0 = stations, 1 = favorites, 2 = history
  property bool cavaDead: false
  property int cavaRestarts: 0
  property bool cavaRestartRequested: false
  property int barCount: 36
  property int barMax: 7
  property int visualFps: 30
  property real sensitivity: 1.0
  property var barValues: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  property string visualStyle: "wave"
  property string radioState: ""
  property string radioTrack: ""
  property string radioStation: ""
  property string note: ""
  property bool playBusy: false
  property bool searchBusy: false
  property string searchQuery: ""
  property var searchRows: []
  property var favoriteStations: []
  property var recentStations: []
  property string musicPlayerPref: "auto"
  property bool prevAppPlaying: false
  property bool prevRadioPlaying: false
  property bool exclusionKnown: false

  readonly property string settingsPath: {
    var home = Quickshell.env("HOME")
    if (!home) return ""
    return home + "/.config/omarchy/mystaryo.media.json"
  }
  readonly property string cavaConf: {
    var u = Qt.resolvedUrl("cava.conf").toString()
    if (u.indexOf("file://") === 0) u = u.substring(7)
    try { return decodeURIComponent(u) } catch (e) { return u }
  }
  readonly property color textColor: Commons.Color.menu.text
  readonly property color subText: Commons.Color.menu.text
  readonly property color accent: Commons.Color.menu.selectedText

  // Media glyphs (Nerd Font md set, same as omarchy.media).
  readonly property string glyphPlay: "\u{F040A}"
  readonly property string glyphPause: "\u{F03E4}"
  readonly property string glyphPrev: "\u{F04AE}"
  readonly property string glyphNext: "\u{F04AD}"
  readonly property string glyphStop: "\uF04D"
  readonly property string glyphClose: "\uF00D"
  readonly property string glyphHeart: "\uF004"
  readonly property string glyphMusic: "\uF001"
  readonly property string glyphShuffle: "\uF074"
  readonly property string glyphGear: "\uF013"
  readonly property string glyphSearch: "\uF002"

  // ---- settings (shared mystaryo.media.json) ----
  FileView {
    id: settingsFile
    path: root.settingsPath
    preload: true
    watchChanges: false
    printErrors: false
    onLoaded: {
      try {
        var j = JSON.parse(text())
        if (!j) return
        if (typeof j.visualStyle === "string") {
          var vs = j.visualStyle
          if (vs === "eclipse") vs = "prism"
          if (vs === "halo" || vs === "waveform") vs = "vinyl"
          if (vs === "comet") vs = "cascade"
          if (vs === "orbit") vs = "kaleido"
          if (vs === "vortex" || vs === "lissajous") vs = "plinko"
          if (vs === "bubbles" || vs === "lava") vs = "formation"
          if (vs === "flock") vs = "formation"
          if (root.styleList().indexOf(vs) >= 0) root.visualStyle = vs
        }
        if (typeof j.sensitivity === "number" && isFinite(j.sensitivity))
          root.sensitivity = Math.max(0.3, Math.min(2.5, j.sensitivity))
        if (typeof j.visualFps === "number" && [10, 15, 20, 30, 60].indexOf(j.visualFps) >= 0) {
          var changed = j.visualFps !== root.visualFps
          root.visualFps = j.visualFps
          if (changed && root.settingsReady) { root.cavaRestartRequested = true; cavaProc.running = false }
        }
        if (typeof j.musicPlayer === "string" && j.musicPlayer !== "")
          root.musicPlayerPref = j.musicPlayer.toLowerCase()
        if (Array.isArray(j.favoriteStations)) root.favoriteStations = j.favoriteStations
      } catch (e) {}
      root.settingsReady = true
    }
  }
  property bool settingsReady: false
  function savePatch(patch) {
    var p = root.settingsPath
    if (p === "") return
    var payload = JSON.stringify(patch)
    runCmd(["python3", "-c", "import json,os,sys; p=sys.argv[1];\ntry:\n d=json.load(open(p))\nexcept Exception:\n d={}\nif not isinstance(d,dict): d={}\ntry:\n v=json.load(sys.stdin)\n if isinstance(v,dict): d.update(v)\nexcept Exception:\n pass\nos.makedirs(os.path.dirname(p),exist_ok=True)\nopen(p,'w').write(json.dumps(d))", p], null, payload)
  }
  function styleList() {
    try { if (viz.item && viz.item.styles) return viz.item.styles } catch (e) {}
    return ["wave", "bars", "bloom", "blocks", "dots", "blob", "radar", "tide", "stars", "helix", "aurora", "lightning", "particles", "pulse", "ecg", "vinyl", "prism", "cascade", "kaleido", "plinko", "formation", "pendulum", "spiral"]
  }
  function setStyle(s) {
    if (root.styleList().indexOf(s) < 0) return
    root.visualStyle = s
    root.savePatch({ visualStyle: s })
    try { if (viz.item) viz.item.requestPaint() } catch (e) {}
  }
  function cycleStyle(dir) {
    var list = root.styleList()
    var i = list.indexOf(root.visualStyle)
    if (i < 0) i = 0
    root.setStyle(list[(i + dir + list.length) % list.length])
  }

  // ---- open/close (panel framework calls toggle/open/close) ----
  function open(payloadJson) {
    root.opened = true
    root.refreshState()
    root.loadHistory()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }
  function close() { root.opened = false }
  function toggle() { root.opened ? root.close() : root.open("{}") }
  function handleKey(event) {
    if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true; return }
    if (searchInput.activeFocus) return
    if (event.key === Qt.Key_Space) { root.tabIndex === 1 ? root.toggleTransport() : root.toggleSelected(); event.accepted = true }
    else if (event.key === Qt.Key_Right) { root.cycleStyle(1); event.accepted = true }
    else if (event.key === Qt.Key_Left) { root.cycleStyle(-1); event.accepted = true }
    else if (event.key === Qt.Key_Tab) { root.tabIndex = (root.tabIndex + 1) % 3; event.accepted = true }
  }

  // ---- cava spectrum pipe (same private fifo bridge as the bar widget) ----
  function parseFrame(line) {
    try {
      var parts = String(line).split(";")
      var count = 0
      for (var i = 0; i < parts.length; i++) if (parts[i] !== "") count++
      if (count < root.barCount) return
      var per = Math.floor(count / root.barCount)
      var out = []
      var pos = 0
      for (var b = 0; b < root.barCount; b++) {
        var m = 0
        for (var k = 0; k < per; k++) {
          while (pos < parts.length && parts[pos] === "") pos++
          var v = parseInt(parts[pos++], 10)
          if (isNaN(v) || v < 0) v = 0
          if (v > m) m = v
        }
        out.push(m > root.barMax ? root.barMax : m)
      }
      root.barValues = out
    } catch (e) {}
  }
  Process {
    id: cavaProc
    command: ["sh", "-c", "R=${XDG_RUNTIME_DIR:-}; [ -n \"$R\" ] || exit 1; D=\"$R/mystaryo-media\"; umask 077; mkdir -p \"$D\" || exit 1; [ ! -L \"$D\" ] && [ -d \"$D\" ] || exit 1; chmod 700 \"$D\" || exit 1; [ \"$(stat -c %u \"$D\")\" = \"$(id -u)\" ] || exit 1; F=\"$D/cava.fifo\"; if [ -e \"$F\" ]; then [ ! -L \"$F\" ] && [ -p \"$F\" ] || exit 1; [ \"$(stat -c %u \"$F\")\" = \"$(id -u)\" ] || exit 1; chmod 600 \"$F\" || exit 1; else mkfifo -m 600 \"$F\" || exit 1; fi; M=$(pactl get-default-sink).monitor || exit 1; parecord --device=\"$M\" --format=s16le --rate=48000 --channels=2 --latency-msec=50 --process-time-msec=20 --raw \"$F\" & REC=$!; trap \"kill $REC 2>/dev/null; rm -f \\\"$F\\\"\" EXIT; sed -e 's/^framerate = .*/framerate = " + root.visualFps + "/' -e \"s|^source = .*|source = $F|\" \"" + root.cavaConf + "\" | cava -p /dev/stdin"]
    running: !root.cavaDead
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(data) { root.parseFrame(data) }
    }
    stderr: StdioCollector { waitForEnd: false }
    onExited: {
      if (root.cavaRestartRequested) {
        root.cavaRestartRequested = false
        root.cavaRestarts = 0
        restartTimer.restart()
        return
      }
      if (root.cavaRestarts >= 5) { root.cavaDead = true; return }
      root.cavaRestarts++
      restartTimer.start()
    }
  }
  Timer {
    id: restartTimer
    interval: 2000
    repeat: false
    onTriggered: if (!root.cavaDead) cavaProc.running = true
  }

  // ---- one-shot process + cliamp IPC (v3 protocol) ----
  Component {
    id: procFactory
    Process {
      property var callback: null
      property string stdinText: ""
      stdout: StdioCollector { id: out; waitForEnd: true }
      stdinEnabled: stdinText !== ""
      onStarted: {
        if (stdinText !== "") { write(stdinText); stdinEnabled = false }
      }
      onExited: function(exitCode, exitStatus) {
        var cb = callback
        var txt = out.text
        callback = null
        if (cb) cb(txt, exitCode)
        destroy()
      }
    }
  }
  function runCmd(args, cb, stdinText, timeoutMs) {
    try {
      var p = procFactory.createObject(root, { command: args, callback: cb, stdinText: stdinText || "" })
      p.running = true
      var ms = timeoutMs || 0
      if (ms > 0) {
        (function(proc, wait) {
          var t = Qt.createQmlObject("import QtQuick; Timer { interval: " + wait + "; repeat: false }", root)
          t.triggered.connect(function() {
            try { if (proc && proc.running) proc.running = false } catch (e) {}
            try { t.destroy() } catch (e2) {}
          })
          var orig = proc.callback
          proc.callback = function(txt, code) {
            try { t.stop(); t.destroy() } catch (e) {}
            if (orig) orig(txt, code)
          }
          t.start()
        })(p, ms)
      }
    } catch (e) { if (cb) cb("", 1) }
  }
  property string lastError: ""
  function cliampCall(op, params, onDone) {
    var p = params || {}
    var timeout = (op === "queue.add") ? 25000 : 8000
    var args = ["cliamp", "remote", "call", op, "--params", JSON.stringify(p), "--timeout", (timeout / 1000) + "s"]
    runCmd(args, function(out) {
      var res = null
      try {
        var j = JSON.parse(out)
        if (j && j.code) root.lastError = String(j.message || j.code).substring(0, 160)
        else if (j) res = j
        else root.lastError = String(out).substring(0, 160)
      } catch (e) { root.lastError = String(out).substring(0, 160) }
      onDone(res)
    }, "", timeout + 5000)
  }
  function refreshState() {
    runCmd(["cliamp", "remote", "state"], function(out) {
      try {
        var j = JSON.parse(out)
        if (!j || !j.player) return
        root.radioState = String(j.player.state || "")
        var t = j.track || (j.queue && j.queue.current) || null
        if (t) {
          root.radioTrack = String(t.title || "")
          root.radioStation = String(t.station || t.title || "")
        }
      } catch (e) {}
      root.checkExclusion()
    }, "", 8000)
  }
  // Always-on exclusion watch (panel is keepLoaded): catching a
  // YouTube start while radio plays, even with the panel closed.
  Timer {
    id: exclusionTimer
    interval: 10000
    repeat: true
    running: true
    onTriggered: if (!root.opened && !root.playBusy && !root.searchBusy) root.refreshState()
  }
  Timer {
    id: pollTimer
    interval: 3000
    repeat: true
    running: root.opened
    onTriggered: if (!root.playBusy && !root.searchBusy) root.refreshState()
  }
  function ensureDaemon(cb) {
    runCmd(["cliamp", "remote", "state"], function(out) {
      var up = false
      try { var j = JSON.parse(out); up = !!(j && j.player) } catch (e) {}
      if (up) { cb(); return }
      root.note = "Starting Radio…"
      runCmd(["sh", "-c", "setsid cliamp -d >/dev/null 2>&1 &"], function() {
        var tries = 0
        var wait = function() {
          runCmd(["cliamp", "remote", "state"], function(out2) {
            var up2 = false
            try { var j2 = JSON.parse(out2); up2 = !!(j2 && j2.player) } catch (e2) {}
            if (up2) { root.note = ""; cb() }
            else if (++tries < 10) { Qt.callLater(wait) }
            else root.note = "Radio didn't start."
          }, "", 8000)
        }
        wait()
      }, "", 8000)
    }, "", 8000)
  }
  function playStation(station) {
    if (root.playBusy || !station || !station.path) return
    root.playBusy = true
    root.note = "Loading " + station.label + "…"
    ensureDaemon(function() {
      root.pausePlayingApps()
      cliampCall("queue.add", { tracks: [{ title: station.label, path: station.path, stream: true }], play: true }, function(res) {
        root.playBusy = false
        if (res !== null) { root.note = ""; root.refreshState(); root.loadHistory() }
        else root.note = "Couldn't start " + station.label + (root.lastError !== "" ? " (" + root.lastError + ")" : "")
      })
    })
  }
  function toggleTransport() {
    if (root.radioState === "playing" || root.radioState === "paused") {
      if (root.radioState === "paused") root.pausePlayingApps()
      cliampCall("player.toggle", {}, function() { root.refreshState() })
    } else root.toggleSelected()
  }
  // Mutual exclusion: radio and MPRIS apps never play together.
  // Starting one side pauses the other (rising edges only, loop-free).
  function pausePlayingApps() {
    var pool = root.livePlayers
    for (var i = 0; i < pool.length; i++) {
      try { if (pool[i].isPlaying) pool[i].pause() } catch (e) {}
    }
  }
  function anyAppPlaying() {
    var pool = root.livePlayers
    for (var i = 0; i < pool.length; i++) if (pool[i].isPlaying) return true
    return false
  }
  function checkExclusion() {
    var appNow = root.anyAppPlaying()
    var radioNow = root.radioState === "playing"
    if (root.exclusionKnown) {
      if (appNow && !root.prevAppPlaying && radioNow) {
        cliampCall("player.pause", {}, function() { root.refreshState() })
      } else if (radioNow && !root.prevRadioPlaying && appNow) {
        root.pausePlayingApps()
      }
    } else {
      root.exclusionKnown = true
    }
    root.prevAppPlaying = appNow
    root.prevRadioPlaying = radioNow
  }
  function stopRadio() { cliampCall("player.stop", {}, function() { root.refreshState() }) }
  function runSearch() {
    var q = root.searchQuery.trim()
    if (q === "" || root.searchBusy) return
    root.searchBusy = true
    root.note = "Searching…"
    cliampCall("provider.search", { provider: "radio", query: q, offset: 0, limit: 30 }, function(res) {
      root.searchBusy = false
      var rows = []
      try {
        var items = (res && res.items) || []
        for (var i = 0; i < items.length; i++) {
          var it = items[i]
          var label = String(it.name || it.title || it.path || "")
          var path = String(it.path || it.url || it.stream || "")
          if (label !== "" && path !== "") rows.push({ label: label, path: path })
        }
      } catch (e) {}
      root.searchRows = rows
      root.note = rows.length === 0 ? ("No results for '" + q + "'.") : (rows.length + " results")
    })
  }
  function isFavorite(station) {
    if (!station) return false
    for (var i = 0; i < root.favoriteStations.length; i++)
      if (root.favoriteStations[i].path === station.path) return true
    return false
  }
  function loadHistory() {
    cliampCall("history.list", { limit: 50 }, function(res) {
      var seen = {}
      var out = []
      try {
        var items = (res && res.items) || []
        for (var i = 0; i < items.length; i++) {
          var t = items[i].track || items[i]
          var path = String(t.path || t.url || t.stream || "")
          var label = String(t.title || t.station || t.name || path)
          if (path === "" || seen[path]) continue
          seen[path] = true
          out.push({ label: label, path: path })
          if (out.length >= 12) break
        }
      } catch (e) {}
      root.recentStations = out
    })
  }
  function toggleFavorite(station) {
    if (!station || !station.path) return
    var next = []
    var found = false
    for (var i = 0; i < root.favoriteStations.length; i++) {
      if (root.favoriteStations[i].path === station.path) { found = true; continue }
      next.push(root.favoriteStations[i])
    }
    if (!found) next.push({ label: String(station.label || station.path), path: station.path })
    root.favoriteStations = next.slice(-30)
    root.savePatch({ favoriteStations: root.favoriteStations })
  }

  // ---- MPRIS now playing ----
  function isCliampP(p) {
    try { return String(p.dbusName || "").indexOf("cliamp") !== -1 } catch (e) { return false }
  }
  function normId(p) {
    try {
      return String(p.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance[0-9]+$/, "").toLowerCase()
    } catch (e) { return "" }
  }
  readonly property var livePlayers: {
    var pool = []
    var list = Mpris.players ? Mpris.players.values : []
    for (var i = 0; i < list.length; i++) if (!isCliampP(list[i])) pool.push(list[i])
    return pool
  }
  readonly property var selectedPlayer: {
    var pool = root.livePlayers
    var pref = String(root.musicPlayerPref || "auto").toLowerCase()
    if (pref !== "" && pref !== "auto") {
      for (var i = 0; i < pool.length; i++) {
        var id = normId(pool[i])
        var label = String(pool[i].identity || pool[i].desktopEntry || "").toLowerCase()
        if (id === pref || label === pref || id.indexOf(pref) !== -1 || pref.indexOf(id) !== -1) return pool[i]
      }
    }
    for (var j = 0; j < pool.length; j++) if (pool[j].isPlaying) return pool[j]
    return pool.length > 0 ? pool[0] : null
  }
  function setPlayerPref(id) {
    root.musicPlayerPref = String(id || "auto").toLowerCase()
    root.savePatch({ musicPlayer: root.musicPlayerPref })
  }
  function canToggle(p) { try { return !!(p && (p.canTogglePlaying || p.canPlay || p.canPause)) } catch (e) { return false } }
  function toggleSelected() {
    var p = root.selectedPlayer
    if (!p) return
    var doToggle = function() {
      try { if (p.canTogglePlaying) { p.togglePlaying(); return } } catch (e) {}
      try { p.isPlaying ? p.pause() : p.play() } catch (e) {}
    }
    // Starting the app pauses radio first (only when it will play).
    if (!p.isPlaying && root.radioState === "playing") {
      cliampCall("player.pause", {}, function() { doToggle(); root.refreshState() })
    } else {
      doToggle()
    }
  }
  function stopSelected() {
    var p = root.selectedPlayer
    if (!p) return
    try { if (typeof p.stop === "function") { p.stop(); return } } catch (e) {}
    try { p.pause() } catch (e) {}
  }
  function stepSelected(dir) {
    var p = root.selectedPlayer
    if (!p) return
    try { dir > 0 ? p.next() : p.previous() } catch (e) {}
  }
  readonly property var topStations: [
    { label: "Lofi", path: "https://radio.cliamp.stream/lofi/stream" },
    { label: "Synthwave", path: "https://radio.cliamp.stream/synthwave/stream" },
    { label: "EDM", path: "https://radio.cliamp.stream/edm/stream" },
    { label: "Omarchy", path: "https://radio.cliamp.stream/omarchy/stream" },
    { label: "NCS", path: "https://radio.cliamp.stream/ncs/stream" },
    { label: "House", path: "https://radio.cliamp.stream/ncs-house/stream" },
    { label: "DnB", path: "https://radio.cliamp.stream/ncs-dnb/stream" },
    { label: "Trap", path: "https://radio.cliamp.stream/ncs-trap/stream" },
    { label: "Phonk", path: "https://radio.cliamp.stream/ncs-phonk/stream" },
    { label: "Pop", path: "https://radio.cliamp.stream/ncs-pop/stream" },
    { label: "Chill", path: "https://radio.cliamp.stream/ncs-chill/stream" }
  ]

  // ---- shared small components ----
  component TabBtn: Rectangle {
    property string label: ""
    property bool active: false
    signal clicked
    width: tabLabel.implicitWidth + Style.space(20)
    height: Style.space(30)
    radius: Style.cornerRadius
    color: active ? root.accent : "transparent"
    border.width: 1
    border.color: active ? root.accent : Commons.Color.menu.border
    Text {
      id: tabLabel
      anchors.centerIn: parent
      text: parent.label
      textFormat: Text.PlainText
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: parent.active
      color: parent.active ? Commons.Color.menu.background : root.textColor
    }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
  }
  component Chip: Rectangle {
    property string label: ""
    property bool active: false
    property bool outlined: true
    property real maxWidth: 0
    signal clicked
    signal rightClicked
    width: ((maxWidth > 0 ? Math.min(chipLabel.implicitWidth, maxWidth) : chipLabel.implicitWidth)) + Style.space(20)
    height: Style.space(32)
    radius: Style.cornerRadius
    color: active ? root.accent : (outlined ? "transparent" : Commons.Color.menu.selectedBackground)
    border.width: outlined ? 1 : 0
    border.color: active ? root.accent : Commons.Color.menu.border
    Text {
      id: chipLabel
      anchors.centerIn: parent
      width: parent.maxWidth > 0 ? Math.min(implicitWidth, parent.maxWidth) : implicitWidth
      text: parent.label
      textFormat: Text.PlainText
      elide: Text.ElideRight
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      color: active ? Commons.Color.menu.background : root.textColor
    }
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) { mouse.button === Qt.RightButton ? parent.rightClicked() : parent.clicked() }
    }
  }
  component StationRow: Rectangle {
    property string label: ""
    property string stationPath: ""
    property bool active: false
    property bool favorited: false
    signal clicked
    signal rightClicked
    width: parent.width
    height: Style.space(38)
    radius: Style.cornerRadius
    color: active ? root.accent : Commons.Color.menu.selectedBackground
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: root.accent
      opacity: !parent.active && hoverArea.containsMouse ? 0.22 : 0
    }
    Text {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(34)
      anchors.verticalCenter: parent.verticalCenter
      text: parent.label
      textFormat: Text.PlainText
      elide: Text.ElideRight
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: parent.active
      color: parent.active ? Commons.Color.menu.background : root.textColor
    }
    Item {
      id: heartBtn
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(30)
      height: Style.space(30)
      Text {
        anchors.centerIn: parent
        text: root.glyphHeart
        textFormat: Text.PlainText
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        color: parent.parent.favorited ? (parent.parent.active ? Commons.Color.menu.background : root.accent) : root.subText
        opacity: parent.parent.favorited ? 1.0 : 0.45
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggleFavorite({ label: parent.parent.label, path: parent.parent.stationPath })
      }
    }
    MouseArea {
      id: hoverArea
      anchors.fill: parent
      anchors.rightMargin: Style.space(34)
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) { mouse.button === Qt.RightButton ? parent.rightClicked() : parent.clicked() }
    }
  }
  component TransportBtn: Button {
    iconSize: Style.font.iconLarge
    foreground: root.textColor
  }

  // ---- UI: small centered card over a scrim ----
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "mystaryo-resonance"

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }
    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    BorderSurface {
      id: card
      width: Math.min(Style.space(470), panel.width - Style.gapsOut * 2)
      height: Math.min(col.implicitHeight + card.contentTopInset + card.contentBottomInset, panel.height - Style.gapsOut * 2)
      anchors.centerIn: parent
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", root.accent, Math.max(1, Style.space(2)))
      padding: Style.space(24)
      bottomPadding: Style.space(12)

      MouseArea { anchors.fill: parent; onClicked: {} }
      Item {
        id: keyCatcher
        width: 0
        height: 0
        focus: root.opened && !searchInput.activeFocus
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) { root.handleKey(event) }
      }

      Column {
        id: col
        anchors.fill: parent
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        anchors.topMargin: card.contentTopInset
        anchors.bottomMargin: card.contentBottomInset
        spacing: Style.space(10)

        // Spectrum header: the big canvas is the creative space.
        Rectangle {
          width: parent.width
          height: Style.space(150)
          radius: Style.cornerRadius
          color: Commons.Color.menu.selectedBackground
          border.width: 1
          border.color: root.accent
          clip: true
          Loader {
            id: viz
            anchors.fill: parent
            anchors.margins: Style.space(10)
            source: Qt.resolvedUrl("Visualizer.qml")
            visible: !root.cavaDead
            Binding { target: viz.item; property: "barValues"; value: root.barValues; when: viz.item !== null }
            Binding { target: viz.item; property: "barCount"; value: root.barCount; when: viz.item !== null }
            Binding { target: viz.item; property: "barMax"; value: root.barMax; when: viz.item !== null }
            Binding { target: viz.item; property: "foreground"; value: root.accent; when: viz.item !== null }
            Binding { target: viz.item; property: "visualStyle"; value: root.visualStyle; when: viz.item !== null }
            Binding { target: viz.item; property: "sensitivity"; value: root.sensitivity; when: viz.item !== null }
            Binding { target: viz.item; property: "frameRate"; value: root.visualFps; when: viz.item !== null }
            Binding { target: viz.item; property: "dead"; value: root.cavaDead; when: viz.item !== null }
          }
          Text {
            anchors.centerIn: parent
            visible: root.cavaDead
            text: root.cavaDead ? root.glyphMusic : (root.radioState === "playing" ? root.glyphMusic : root.glyphPlay)
            textFormat: Text.PlainText
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            color: root.subText
            opacity: 0.8
          }
        }

        // Tabs + close.
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(6)
          TabBtn { id: npTab; label: "Now Playing"; active: root.tabIndex === 0; onClicked: root.tabIndex = 0 }
          TabBtn { id: radioTab; label: "Radio"; active: root.tabIndex === 1; onClicked: root.tabIndex = 1 }
          TabBtn { id: settingsTab; label: root.glyphGear; active: root.tabIndex === 2; onClicked: root.tabIndex = 2 }
        }

        StackLayout {
          id: tabStack
          width: parent.width
          currentIndex: root.tabIndex
          height: tabStack.itemAt(root.tabIndex) ? (root.tabIndex === 1 ? Math.min(radioCol.implicitHeight, Style.space(320)) : tabStack.itemAt(root.tabIndex).implicitHeight) : 0

        // ---- Now Playing tab ----
        Column {
          id: npCol
          width: parent.width
          spacing: Style.space(8)

          Row {
            width: parent.width
            spacing: Style.space(12)
            Rectangle {
              width: Style.space(88)
              height: Style.space(88)
              radius: Style.cornerRadius
              color: Commons.Color.menu.selectedBackground
              clip: true
              Image {
                anchors.fill: parent
                visible: root.selectedPlayer && (root.selectedPlayer.trackArtUrl || root.selectedPlayer.artUrl)
                source: root.selectedPlayer ? (root.selectedPlayer.trackArtUrl || root.selectedPlayer.artUrl || "") : ""
                fillMode: Image.PreserveAspectCrop
              }
              Text {
                anchors.centerIn: parent
                visible: !(root.selectedPlayer && (root.selectedPlayer.trackArtUrl || root.selectedPlayer.artUrl))
                text: root.glyphMusic
                textFormat: Text.PlainText
                font.family: Style.font.family
                font.pixelSize: Style.font.title
                color: root.subText
              }
            }
            Column {
              width: parent.width - Style.space(100)
              spacing: Style.space(3)
              Text {
                width: parent.width
                text: root.selectedPlayer ? (root.selectedPlayer.trackTitle || "Unknown title") : "Nothing playing"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                wrapMode: Text.Wrap
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
                font.bold: true
                color: root.textColor
              }
              Text {
                width: parent.width
                visible: !!(root.selectedPlayer && root.selectedPlayer.trackArtist)
                text: root.selectedPlayer ? root.selectedPlayer.trackArtist : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                color: root.subText
                opacity: 0.75
              }
              Text {
                width: parent.width
                visible: !!(root.selectedPlayer && root.selectedPlayer.trackAlbum)
                text: root.selectedPlayer ? root.selectedPlayer.trackAlbum : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                color: root.subText
                opacity: 0.6
              }
              Text {
                width: parent.width
                text: root.selectedPlayer ? String(root.selectedPlayer.identity || root.selectedPlayer.desktopEntry || "") : "Open a player, or switch to the Radio tab"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                color: root.subText
                opacity: 0.6
              }
            }
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(4)
            enabled: !!root.selectedPlayer
            TransportBtn {
              iconText: root.glyphShuffle
              foreground: root.selectedPlayer && root.selectedPlayer.canShuffle && root.selectedPlayer.shuffle ? root.accent : root.textColor
              enabled: !!(root.selectedPlayer && root.selectedPlayer.canShuffle)
              opacity: enabled ? 1.0 : 0.35
              onClicked: {
                var p = root.selectedPlayer
                if (!p) return
                try { p.shuffle = !p.shuffle } catch (e) {}
              }
            }
            TransportBtn {
              iconText: root.glyphPrev
              enabled: root.selectedPlayer && root.selectedPlayer.canGoPrevious
              opacity: enabled ? 1.0 : 0.4
              onClicked: root.stepSelected(-1)
            }
            TransportBtn {
              iconText: root.selectedPlayer && root.selectedPlayer.isPlaying ? root.glyphPause : root.glyphPlay
              enabled: root.canToggle(root.selectedPlayer)
              opacity: enabled ? 1.0 : 0.4
              onClicked: root.toggleSelected()
            }
            TransportBtn {
              iconText: root.glyphStop
              enabled: root.canToggle(root.selectedPlayer)
              opacity: enabled ? 1.0 : 0.4
              onClicked: root.stopSelected()
            }
            TransportBtn {
              iconText: root.glyphNext
              enabled: root.selectedPlayer && root.selectedPlayer.canGoNext
              opacity: enabled ? 1.0 : 0.4
              onClicked: root.stepSelected(1)
            }
          }

          Flow {
            width: parent.width
            spacing: Style.space(6)
            visible: root.livePlayers.length > 1
            Chip {
              label: "Auto"
              active: root.musicPlayerPref === "auto"
              onClicked: root.setPlayerPref("auto")
            }
            Repeater {
              model: root.livePlayers
              Chip {
                label: String(modelData.identity || modelData.desktopEntry || root.normId(modelData))
                active: root.selectedPlayer === modelData
                onClicked: root.setPlayerPref(root.normId(modelData))
              }
            }
          }
        }

        // ---- Radio tab ----
        Flickable {
          width: parent.width
          height: Math.min(radioCol.implicitHeight, Style.space(320))
          contentWidth: width
          contentHeight: radioCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          Column {
            id: radioCol
          width: parent.width
          spacing: Style.space(8)
          visible: root.tabIndex === 1

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(8)
            Text {
              width: Style.space(250)
              anchors.verticalCenter: parent.verticalCenter
              text: root.radioState === "playing" || root.radioState === "paused"
                ? root.radioTrack + (root.radioStation ? " · " + root.radioState : "")
                : (root.note !== "" ? root.note : "Radio stopped — pick a station")
              textFormat: Text.PlainText
              elide: Text.ElideRight
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.textColor
            }
            TransportBtn {
              iconText: root.radioState === "playing" ? root.glyphPause : root.glyphPlay
              onClicked: root.toggleTransport()
            }
            TransportBtn {
              iconText: root.glyphStop
              onClicked: root.stopRadio()
            }
          }

          Timer {
            id: searchTimer
            interval: 600
            repeat: false
            onTriggered: root.runSearch()
          }
          Rectangle {
            width: parent.width
            height: Style.space(34)
            radius: Style.cornerRadius
            color: Commons.Color.menu.selectedBackground
            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: root.glyphSearch
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.subText
              opacity: 0.7
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runSearch()
              }
            }
            TextInput {
              id: searchInput
              anchors.fill: parent
              anchors.leftMargin: Style.space(32)
              anchors.rightMargin: Style.space(8)
              anchors.topMargin: Style.space(8)
              anchors.bottomMargin: Style.space(8)
              verticalAlignment: Text.AlignVCenter
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.textColor
              clip: true
              onTextChanged: { root.searchQuery = text; searchTimer.restart() }
              onAccepted: root.runSearch()
              Keys.onEscapePressed: { root.close() }
              Text {
                visible: searchInput.text === ""
                text: "Search radio stations…"
                textFormat: Text.PlainText
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                color: root.subText
                opacity: 0.6
              }
            }
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)
            TabBtn { label: "Stations"; active: root.radioSection === 0; onClicked: root.radioSection = 0 }
            TabBtn { label: "Favorites"; active: root.radioSection === 1; onClicked: root.radioSection = 1 }
            TabBtn { label: "History"; active: root.radioSection === 2; onClicked: root.radioSection = 2 }
          }

                                        Column {
                      width: parent.width
                      spacing: Style.space(4)
                      visible: root.radioSection === 0
                      Repeater {
                        model: root.topStations
                        StationRow {
                          stationPath: modelData.path
                          label: modelData.label
                          active: root.radioStation === modelData.label
                          favorited: root.isFavorite(modelData)
                          onClicked: root.playStation(modelData)
                          onRightClicked: root.toggleFavorite(modelData)
                        }
                      }
                    }

          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: root.radioSection === 1
            Text {
              visible: root.favoriteStations.length === 0
              text: "No favorites yet — search for a station and tap its heart, or right-click a station chip."
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.subText
              opacity: 0.7
            }
                                                Column {
                          width: parent.width
                          spacing: Style.space(4)
                          Repeater {
                            model: root.favoriteStations
                            StationRow {
                              stationPath: modelData.path
                              label: modelData.label
                              active: root.radioStation === modelData.label
                              favorited: root.isFavorite(modelData)
                              onClicked: root.playStation(modelData)
                              onRightClicked: root.toggleFavorite(modelData)
                            }
                          }
                        }
          }

          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: root.radioSection === 2
            Text {
              visible: root.recentStations.length === 0
              text: "No history yet — stations you play will show up here."
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.subText
              opacity: 0.7
            }
                                                Column {
                          width: parent.width
                          spacing: Style.space(4)
                          Repeater {
                            model: root.recentStations
                            StationRow {
                              stationPath: modelData.path
                              label: modelData.label
                              active: root.radioStation === modelData.label
                              favorited: root.isFavorite(modelData)
                              onClicked: root.playStation(modelData)
                              onRightClicked: root.toggleFavorite(modelData)
                            }
                          }
                        }
          }

          ListView {
            width: parent.width
            height: Math.min(contentHeight, Style.space(118))
            visible: root.searchRows.length > 0
            clip: true
            model: root.searchRows
            delegate: Rectangle {
              width: ListView.view.width
              height: Style.space(30)
              color: "transparent"
              Row {
                anchors.fill: parent
                spacing: Style.space(6)
                Text {
                  width: parent.width - Style.space(36)
                  anchors.verticalCenter: parent.verticalCenter
                  text: modelData.label
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  color: root.textColor
                }
                Item {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(30)
                  height: Style.space(30)
                  Text {
                    anchors.centerIn: parent
                    text: root.glyphHeart
                    textFormat: Text.PlainText
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    color: root.isFavorite(modelData) ? root.accent : root.subText
                    opacity: root.isFavorite(modelData) ? 1.0 : 0.45
                  }
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleFavorite(modelData)
                  }
                }
              }
              MouseArea {
                anchors.fill: parent
                anchors.rightMargin: Style.space(36)
                cursorShape: Qt.PointingHandCursor
                onClicked: root.playStation(modelData)
              }
            }
          }
        }

        }

        // ---- Settings tab ----
        Column {
          id: settingsCol
          spacing: Style.space(8)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Visual style"
            textFormat: Text.PlainText
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            color: root.subText
            opacity: 0.7
          }

          Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)
            Repeater {
              model: Math.ceil(root.styleList().length / 5)
              Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(6)
                Repeater {
                  model: root.styleList().slice(index * 5, index * 5 + 5)
                  Chip {
                    maxWidth: Style.space(120)
                    label: modelData
                    active: root.visualStyle === modelData
                    onClicked: root.setStyle(modelData)
                  }
                }
              }
            }
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(10)
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "Sensitivity"
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.textColor
            }
            TransportBtn { iconText: "\u2212"; onClicked: { root.sensitivity = Math.max(0.3, Math.round((root.sensitivity - 0.1) * 10) / 10); root.savePatch({ sensitivity: root.sensitivity }) } }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: root.sensitivity.toFixed(1)
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.textColor
            }
            TransportBtn { iconText: "+"; onClicked: { root.sensitivity = Math.min(2.5, Math.round((root.sensitivity + 0.1) * 10) / 10); root.savePatch({ sensitivity: root.sensitivity }) } }
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "FPS"
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              color: root.textColor
            }
            Repeater {
              model: [10, 15, 20, 30, 60]
              Chip {
                label: String(modelData)
                active: root.visualFps === modelData
                onClicked: {
                  root.visualFps = modelData
                  root.savePatch({ visualFps: modelData })
                  root.cavaRestartRequested = true
                  cavaProc.running = false
                }
              }
            }
          }

          Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(4)
            visible: root.livePlayers.length > 0
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: "Music player"
              textFormat: Text.PlainText
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              color: root.subText
              opacity: 0.7
            }
            Row {
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(6)
              Chip {
                label: "Auto"
                active: root.musicPlayerPref === "auto"
                onClicked: root.setPlayerPref("auto")
              }
              Repeater {
                model: root.livePlayers
                Chip {
                  label: String(modelData.identity || modelData.desktopEntry || root.normId(modelData))
                  active: root.selectedPlayer === modelData
                  onClicked: root.setPlayerPref(root.normId(modelData))
                }
              }
            }
          }
        }
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: "style: " + root.visualStyle + "  ·  ←/→ cycles  ·  space play/pause  ·  tab switches"
          textFormat: Text.PlainText
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          color: root.subText
          opacity: 0.55
        }
      }
      // Close button at the card's own top-right corner.
      Rectangle {
        width: Style.space(32)
        height: Style.space(32)
        radius: Style.cornerRadius
        z: 5
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Style.space(10)
        anchors.rightMargin: Style.space(10)
        color: Commons.Color.menu.background
        border.width: 1
        border.color: Commons.Color.menu.border
        Text {
          anchors.centerIn: parent
          text: root.glyphClose
          textFormat: Text.PlainText
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          color: root.textColor
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.close() }
      }
    }

  }


  Component.onCompleted: settingsFile.path = root.settingsPath
}
