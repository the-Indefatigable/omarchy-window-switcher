import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// macOS-style Cmd+Tab over windows, switching live. Hyprland sends the global
// shortcuts below (bound in ~/.config/hypr/bindings.lua):
//   window-switcher:next    Super+Tab          switch to the next window right away;
//                                           the switcher shows while Super is held
//   window-switcher:prev    Super+Shift+Tab    the same, backwards
//   window-switcher:commit  Super released     hide the switcher
// One entry per workspace (all its tiles count once), most recently used first.
// Windows on special workspaces (scratchpads, the agent console) are left out.
// The window list is kept current from Hyprland's events, so a press never
// waits on hyprctl. While open the switcher holds the keyboard, which is how
// it sees Super being let go; Hyprland still shows each window the moment Tab
// picks it, and the window gets the keyboard as the switcher closes.
Item {
  id: root

  property var shell: null
  property var manifest: null

  // A session runs from the first Super+Tab until Super is released.
  property bool opened: false
  property var apps: []
  property int selectedIndex: 0
  property var sessionScreen: null

  // `hyprctl clients -j`, refreshed in the background as windows change.
  property var clients: []
  property bool refreshAgain: false

  // Window addresses (bare hex), most recently focused first, and the focused
  // one. Focus changes the switcher makes during a session only count once
  // Super is released, so walking past a window doesn't reorder the list.
  property var mru: []
  property string activeAddress: ""

  // The workspace on screen. Set the moment the switcher moves, and kept right
  // by Hyprland's events. The focused window can't tell us this: Hyprland sends
  // no focus event when the switcher closes, so after a fast tap it is stale.
  property string currentWorkspace: ""

  // App name and icon by window class (only found entries are kept).
  property var infoCache: ({})

  // omarchy-shell shell call io.github.the-indefatigable.window-switcher setDebug 1  → logs to the shell journal
  property bool debugLog: false

  readonly property int iconSize: Style.space(64)
  readonly property int cellSize: iconSize + Style.space(24)
  readonly property int pad: Style.space(14)
  readonly property var listEvents: ["openwindow", "movewindowv2", "togglegroup",
    "moveintogroup", "moveoutofgroup", "changefloatingmode"]

  function log(message) {
    if (debugLog) console.log("window-switcher: " + message)
  }

  function bareAddress(address) {
    let a = String(address || "").trim().toLowerCase()
    return a.indexOf("0x") === 0 ? a.slice(2) : a
  }

  function moveToFront(address) {
    if (!address) return
    let next = [address]
    for (let i = 0; i < mru.length && next.length < 200; i++)
      if (mru[i] !== address) next.push(mru[i])
    mru = next
  }

  function noteFocus(address) {
    activeAddress = bareAddress(address)
    if (!opened) moveToFront(activeAddress)
  }

  // ── Window list, kept current in the background ─────────────────────────
  Process {
    id: clientsProc
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        let list = null
        try { list = JSON.parse(text) } catch (e) {}
        if (!Array.isArray(list)) return
        root.clients = list
        root.dropMissing(list)
        if (root.mru.length === 0) root.seed(list)
      }
    }
    onExited: {
      if (root.refreshAgain) {
        root.refreshAgain = false
        Qt.callLater(root.refresh)
      }
    }
  }

  function refresh() {
    if (clientsProc.running) { refreshAgain = true; return }
    clientsProc.running = true
  }

  // At most one refresh per 30 ms however fast events arrive.
  Timer { id: refreshTimer; interval: 30; onTriggered: root.refresh() }
  function scheduleRefresh() { if (!refreshTimer.running) refreshTimer.start() }

  // Start from Hyprland's own focus history.
  function seed(list) {
    let known = list.filter(function(c) { return c && c.focusHistoryID >= 0 })
    known.sort(function(a, b) { return a.focusHistoryID - b.focusHistoryID })
    mru = known.map(function(c) { return root.bareAddress(c.address) })
    if (!activeAddress && known.length > 0 && known[0].focusHistoryID === 0) activeAddress = mru[0]
  }

  Component.onCompleted: {
    if (Hyprland.focusedWorkspace) currentWorkspace = String(Hyprland.focusedWorkspace.id)
    refresh()
  }

  // The switcher's own line to Hyprland's events. Quickshell's shared one does
  // not come back after Hyprland drops it, which left the switcher offering
  // windows that were long closed. This one reconnects and catches up.
  Socket {
    id: events
    path: Hyprland.eventSocketPath
    connected: true
    parser: SplitParser {
      onRead: function(line) {
        let cut = line.indexOf(">>")
        if (cut > 0) root.handleEvent(line.slice(0, cut), line.slice(cut + 2))
      }
    }
    onConnectionStateChanged: {
      root.log("event socket " + (connected ? "connected" : "lost"))
      if (connected) { workspaceProc.running = true; root.refresh() }
      else reconnectTimer.restart()
    }
  }
  Timer {
    id: reconnectTimer
    interval: 500
    repeat: true
    onTriggered: { if (events.connected) stop(); else events.connected = true }
  }
  Process {
    id: workspaceProc
    command: ["hyprctl", "activeworkspace", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.currentWorkspace = String(JSON.parse(text).id) } catch (e) {}
      }
    }
  }

  function handleEvent(name, data) {
      if (name === "activewindowv2") {
        root.noteFocus(data === "," ? "" : data)
        root.scheduleRefresh()      // a tabbed group may show another window now
      } else if (name === "workspacev2") {
        root.currentWorkspace = data.split(",")[0]
      } else if (name === "focusedmonv2") {
        root.currentWorkspace = data.split(",").pop()
      } else if (name === "closewindow") {
        root.dropWindow(data)
        root.scheduleRefresh()
      } else if (root.listEvents.indexOf(name) !== -1) {
        root.scheduleRefresh()
      }
  }

  // Take windows that turn out to be gone off an open switcher.
  function dropMissing(list) {
    if (!opened) return
    let alive = {}
    for (let i = 0; i < list.length; i++) alive[bareAddress(list[i].address)] = true
    let gone = apps.filter(function(a) { return !alive[a.address] })
    for (let j = 0; j < gone.length; j++) dropWindow(gone[j].address)
  }

  function dropWindow(address) {
    let a = bareAddress(address)
    clients = clients.filter(function(c) { return root.bareAddress(c.address) !== a })
    if (!opened) return
    let index = -1
    for (let i = 0; i < apps.length; i++) if (apps[i].address === a) index = i
    if (index < 0) return
    let next = apps.slice()
    next.splice(index, 1)
    if (next.length === 0) { opened = false; apps = []; return }
    if (index < selectedIndex || selectedIndex >= next.length) selectedIndex = Math.max(0, selectedIndex - 1)
    apps = next
  }

  function appInfo(appClass) {
    let cached = infoCache[appClass]
    if (cached) return cached
    let entry = DesktopEntries.heuristicLookup(appClass)
    let names = []
    if (entry && entry.icon) names.push(entry.icon)
    names.push(appClass)
    names.push(String(appClass).toLowerCase())
    let icon = ""
    for (let i = 0; i < names.length && !icon; i++) icon = Quickshell.iconPath(names[i], true)
    let info = {
      name: entry && entry.name ? entry.name : appClass,
      icon: icon || Quickshell.iconPath("application-x-executable", true)
    }
    if (entry) infoCache[appClass] = info
    return info
  }

  // One entry per workspace, most recently used first. Tiles side by side,
  // tabbed groups and floating windows on a workspace all count as that one
  // entry, shown by (and switching to) the window used there last.
  function buildWindows() {
    let titles = {}
    let toplevels = Hyprland.toplevels.values
    for (let t = 0; t < toplevels.length; t++)
      titles[bareAddress(toplevels[t].address)] = toplevels[t].title
    let byWorkspace = {}
    let count = {}
    let order = []
    for (let i = 0; i < clients.length; i++) {
      let c = clients[i]
      if (!c || !c.mapped || c.hidden || !c["class"]) continue
      if (!c.workspace || !(c.workspace.id >= 1)) continue   // special workspaces
      let key = String(c.workspace.id)
      count[key] = (count[key] || 0) + 1
      let address = bareAddress(c.address)
      let rank = mru.indexOf(address)
      if (rank < 0) rank = 100000 + (c.focusHistoryID >= 0 ? c.focusHistoryID : 1000 + i)
      let existing = byWorkspace[key]
      if (existing && existing.rank <= rank) continue
      let info = appInfo(c["class"])
      let title = String(titles[address] !== undefined ? titles[address] : (c.title || "")).trim()
      let item = {
        address: address,
        workspace: key,
        rank: rank,
        icon: info.icon,
        name: title && title !== info.name ? info.name + " — " + title : info.name
      }
      if (existing) order[order.indexOf(existing)] = item
      else order.push(item)
      byWorkspace[key] = item
    }
    for (let j = 0; j < order.length; j++) {
      let others = count[order[j].workspace] - 1
      if (others > 0) order[j].name += "  (+" + others + ")"
    }
    // The workspace on screen always comes first, so the next one is a real move.
    order.sort(function(a, b) {
      let ac = a.workspace === root.currentWorkspace, bc = b.workspace === root.currentWorkspace
      return ac !== bc ? (ac ? -1 : 1) : a.rank - b.rank
    })
    return order
  }

  function focusedScreen() {
    let monitor = Hyprland.focusedMonitor
    let screens = Quickshell.screens
    for (let i = 0; i < screens.length; i++)
      if (monitor && screens[i].name === monitor.name) return screens[i]
    return screens.length > 0 ? screens[0] : null
  }

  function focusWindow(app) {
    if (!app || !/^[0-9a-f]+$/.test(app.address)) return
    currentWorkspace = app.workspace
    let target = "window = \"address:0x" + app.address + "\""
    Hyprland.dispatch("hl.dsp.focus({ " + target + " })")
    Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
  }

  // ── Session ──────────────────────────────────────────────────────────────
  // Super+Tab / Super+Shift+Tab: switch at once, and show the switcher.
  function step(delta) {
    delta = Number(delta) < 0 ? -1 : 1
    if (!opened) {
      let list = buildWindows()
      log("open: " + list.length + " windows, active " + activeAddress)
      if (list.length === 0) return
      apps = list
      // The first press always leaves the workspace on screen.
      if (delta > 0) selectedIndex = list.length > 1 && list[0].workspace === currentWorkspace ? 1 : 0
      else selectedIndex = list.length - 1
      sessionScreen = focusedScreen()
      focusTimer.stop()
      opened = true
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    } else {
      selectedIndex = (selectedIndex + delta + apps.length) % apps.length
    }
    log("switch to " + apps[selectedIndex].name)
    focusWindow(apps[selectedIndex])
    refresh()      // recheck against the real windows, in the background
  }

  // Super released: the window is already on screen; hide the switcher, hand
  // the window the keyboard, and remember where it ended.
  function finish() {
    if (!opened) return
    let app = apps[selectedIndex]
    opened = false
    if (app) moveToFront(app.address)
    log("finish on " + (app ? app.name : "nothing"))
    pendingFocus = app
    focusTries = 0
    if (app) focusTimer.restart()
  }

  // While the switcher holds the keyboard, Hyprland shows the window a focus
  // asks for but keeps the keyboard where it was. Once the switcher is gone,
  // focus again until the window really has it.
  property var pendingFocus: null
  property int focusTries: 0
  Timer {
    id: focusTimer
    interval: 25
    repeat: true
    onTriggered: {
      let app = root.pendingFocus
      if (!app || root.opened || root.activeAddress === app.address || root.focusTries >= 10) {
        stop()
        root.pendingFocus = null
        return
      }
      root.focusTries++
      root.focusWindow(app)
    }
  }


  // The shell calls these.
  function open(payloadJson) {
    let payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) {}
    step(payload && payload.step === -1 ? -1 : 1)
  }
  function close() { finish() }
  function cancel() {
    finish()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "io.github.the-indefatigable.window-switcher")
  }

  // Checks from a terminal: omarchy-shell shell call io.github.the-indefatigable.window-switcher debugState ""
  function debugState() {
    return JSON.stringify({ opened: opened, sel: selectedIndex, active: activeAddress,
      apps: apps.map(function(a) { return a.name }) })
  }
  function debugDropEvents() { events.connected = false; return "dropped" }
  function setDebug(on) {
    debugLog = String(on) === "1" || String(on) === "true"
    return debugLog ? "on" : "off"
  }

  GlobalShortcut {
    appid: "window-switcher"
    name: "next"
    description: "Window switcher: next window"
    onPressed: { root.log("next"); root.step(1) }
  }
  GlobalShortcut {
    appid: "window-switcher"
    name: "prev"
    description: "Window switcher: previous window"
    onPressed: { root.log("prev"); root.step(-1) }
  }
  // Bound to the Super keys' release. Hyprland may deliver it as a press or a
  // release; either ends the session, and does nothing when none is running.
  GlobalShortcut {
    appid: "window-switcher"
    name: "commit"
    description: "Window switcher: hide (Super released)"
    onPressed: { root.log("commit pressed"); root.finish() }
    onReleased: { root.log("commit released"); root.finish() }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Just the card, centered on the monitor that had focus.
  PanelWindow {
    id: panel
    visible: root.opened
    screen: root.sessionScreen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "window-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    implicitWidth: card.width
    implicitHeight: card.height

    // Super+Tab still reaches Hyprland's bindings while this has the keyboard;
    // this only watches for Super being let go (and Escape).
    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.onReleased: function(event) {
        if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R || event.key === Qt.Key_Meta) {
          // A quick Cmd+Tab tap lets go of Super ~50 ms after the switcher opens;
          // that release is real and must close it.
          root.log("qt super release")
          root.finish()
          event.accepted = true
        }
      }
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) { root.finish(); event.accepted = true }
      }
    }

    BorderSurface {
      id: card
      readonly property real maxRowWidth: (root.sessionScreen ? root.sessionScreen.width : 1280)
        - Style.gapsOut * 4 - root.pad * 2
      width: Math.min(row.implicitWidth, maxRowWidth) + root.pad * 2 + contentLeftInset + contentRightInset
      height: root.cellSize + label.implicitHeight + Style.space(8) + root.pad * 2 + contentTopInset + contentBottomInset
      radius: Math.max(Style.cornerRadius, Style.space(12))
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))

      Column {
        anchors.centerIn: parent
        spacing: Style.space(8)

        ListView {
          id: row
          orientation: ListView.Horizontal
          implicitWidth: Math.max(root.cellSize, root.apps.length * root.cellSize)
          width: Math.min(implicitWidth, card.maxRowWidth)
          height: root.cellSize
          clip: true
          interactive: false
          model: root.apps
          currentIndex: root.selectedIndex
          highlightMoveDuration: 0
          onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

          delegate: Rectangle {
            required property int index
            required property var modelData
            width: root.cellSize
            height: root.cellSize
            radius: Math.max(Style.cornerRadius, Style.space(10))
            color: index === root.selectedIndex ? Commons.Color.menu.selectedBackground : "transparent"
            border.width: index === root.selectedIndex ? Math.max(1, Style.space(2)) : 0
            border.color: Commons.Color.menu.selectedText

            Image {
              anchors.centerIn: parent
              width: root.iconSize
              height: root.iconSize
              sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
              fillMode: Image.PreserveAspectFit
              smooth: true
              mipmap: true
              source: parent.modelData.icon
            }

            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.selectedIndex = parent.index
                root.focusWindow(parent.modelData)
                root.finish()
              }
            }
          }
        }

        Text {
          id: label
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(implicitWidth, row.width)
          textFormat: Text.PlainText
          text: root.apps.length > 0 && root.apps[root.selectedIndex] ? root.apps[root.selectedIndex].name : strings.t("noApps")
          color: Commons.Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.title
          elide: Text.ElideRight
        }
      }
    }
  }
}
