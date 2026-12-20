import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CineModel.js" as Model

// CineLens: instant movie & TV show IMDb + Rotten Tomatoes lookup for the Omarchy top bar.
BarWidget {
  id: root

  property bool popupOpen: false
  property bool settingsOpen: false
  property bool demoMode: false

  property bool hasMdblistKey: false
  property string searchQuery: ""
  property var searchResults: []
  property bool searching: false
  property bool dropdownOpen: false
  property var selectedTitle: null
  property bool loadingDetails: false
  property var history: []

  property string lastError: ""
  property string toastText: ""
  property bool toastIsError: false

  property string queuedSearchQuery: ""
  property string queuedDetailsId: ""
  property string queuedDetailsType: "movie"
  property string queuedDetailsTitle: ""
  property bool queuedDetailsForce: false
  property bool statusLoaded: false
  property string previewCountry: ""

  readonly property string country: previewCountry || Model.normalizeCountry(setting("country", "US"))
  readonly property int maxHistory: Math.max(0, Math.min(20, Math.round(Number(setting("maxHistory", 8)))))
  readonly property var demoData: demoMode ? Model.buildDemoState() : null
  readonly property bool effHasKey: (demoMode && demoData) ? demoData.hasMdblistKey : hasMdblistKey
  readonly property var effResults: (demoMode && demoData) ? demoData.searchResults : searchResults
  readonly property var effSelected: (demoMode && demoData) ? demoData.selected : selectedTitle
  readonly property var effHistory: (demoMode && demoData) ? demoData.history : history

  readonly property string pluginDir: {
    var u = String(Qt.resolvedUrl("."))
    if (u.indexOf("file://") === 0) u = u.slice(7)
    return u.replace(/\/+$/, "")
  }
  readonly property string helperPath: pluginDir + "/helpers/cine_helper.py"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n").toString()
  }

  function _showToast(msg, isErr) {
    toastText = Model.truncateText(msg, 140)
    toastIsError = Boolean(isErr)
    if (toastText) toastTimer.restart()
  }

  function _persistPatch(patch) {
    var next = Model.mergeInlineSettings(root.settings, patch)
    next.id = root.moduleName
    root.settings = next
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, next)
    }
  }

  function setCountry(nextCountry) {
    var clean = Model.normalizeCountry(nextCountry)
    if (demoMode) {
      previewCountry = clean
      return
    }
    _persistPatch({ country: clean })
    _showToast(strings.t("toast.regionChanged").arg(clean), false)
    if (selectedTitle && selectedTitle.imdbId) {
      fetchDetails(selectedTitle.imdbId, selectedTitle.type || "movie", selectedTitle.title || "", false)
    }
  }

  function open() {
    popupOpen = true
    if (!demoMode && !statusLoaded) {
      loadStatus()
    }
  }

  function close() {
    popupOpen = false
  }

  function openWebUrl(rawUrl, label) {
    var safe = Model.sanitizeWebUrl(rawUrl)
    if (!safe) return
    if (demoMode) {
      _showToast(strings.t("toast.opening").arg(label || safe), false)
      return
    }
    Quickshell.execDetached(["xdg-open", safe])
    _showToast(strings.t("toast.opening").arg(label || safe), false)
  }

  function loadStatus() {
    if (demoMode || statusProc.running) return
    statusProc.buf = ""
    statusProc.command = ["python3", "-B", helperPath, "status"]
    statusProc.running = true
    statusWatchdog.restart()
  }

  function runSearch(query) {
    var q = String(query || "").trim()
    searchQuery = q
    lastError = ""
    if (demoMode) return
    if (q.length < 2) {
      searchResults = []
      searching = false
      return
    }
    if (searchProc.running) {
      queuedSearchQuery = q
      searching = true
      return
    }
    searching = true
    searchProc.buf = ""
    searchProc.activeQuery = q
    searchProc.command = ["python3", "-B", helperPath, "search", q]
    searchProc.running = true
    searchWatchdog.restart()
  }

  function clearSearch() {
    searchQuery = ""
    queuedSearchQuery = ""
    searchResults = []
    searching = false
    lastError = ""
  }

  function fetchDetails(imdbId, titleType, titleHint, force) {
    var iid = String(imdbId || "").trim()
    var kind = (titleType === "series") ? "series" : "movie"
    var hint = String(titleHint || "").trim()
    if (demoMode || !iid) return
    lastError = ""
    if (detailsProc.running) {
      queuedDetailsId = iid
      queuedDetailsType = kind
      queuedDetailsTitle = hint
      queuedDetailsForce = Boolean(force)
      loadingDetails = true
      return
    }
    loadingDetails = true
    detailsProc.buf = ""
    var cmd = ["python3", "-B", helperPath, "details", iid, "--type", kind, "--country", root.country]
    if (hint) {
      cmd.push("--title")
      cmd.push(hint)
    }
    if (force) cmd.push("--force")
    detailsProc.command = cmd
    detailsProc.running = true
    detailsWatchdog.restart()
  }

  function saveApiKey(apiKey) {
    if (demoMode || saveConfigProc.running) return
    var k = String(apiKey || "").trim()
    lastError = ""
    saveConfigProc.buf = ""
    saveConfigProc.removing = (k.length === 0)
    saveConfigProc.payload = JSON.stringify({ mdblistApiKey: k }) + "\n"
    saveConfigProc.stdinEnabled = true
    saveConfigProc.command = ["python3", "-B", helperPath, "save-config"]
    saveConfigProc.running = true
    configWatchdog.restart()
  }

  function clearHistory() {
    if (demoMode || clearHistProc.running) return
    clearHistProc.buf = ""
    clearHistProc.command = ["python3", "-B", helperPath, "clear-history"]
    clearHistProc.running = true
  }

  function requestPaste() {
    if (demoMode || pasteProc.running) return
    pasteProc.buf = ""
    pasteProc.command = ["python3", "-B", helperPath, "paste"]
    pasteProc.running = true
    pasteWatchdog.restart()
  }

  Component.onCompleted: {
    if (!demoMode) loadStatus()
  }

  Component.onDestruction: {
    toastTimer.stop()
    statusWatchdog.stop()
    searchWatchdog.stop()
    detailsWatchdog.stop()
    configWatchdog.stop()
    pasteWatchdog.stop()
    if (statusProc.running) statusProc.running = false
    if (searchProc.running) searchProc.running = false
    if (detailsProc.running) detailsProc.running = false
    if (saveConfigProc.running) saveConfigProc.running = false
    if (clearHistProc.running) clearHistProc.running = false
    if (pasteProc.running) pasteProc.running = false
  }

  Timer {
    id: toastTimer
    interval: 3200
    repeat: false
    onTriggered: root.toastText = ""
  }

  Timer {
    id: statusWatchdog
    interval: 5000
    repeat: false
    onTriggered: if (statusProc.running) statusProc.running = false
  }

  Timer {
    id: searchWatchdog
    interval: 9000
    repeat: false
    onTriggered: {
      if (searchProc.running) {
        searchProc.running = false
        root.searching = false
        root.lastError = strings.t("error.searchFailed")
      }
    }
  }

  Timer {
    id: detailsWatchdog
    interval: 12000
    repeat: false
    onTriggered: {
      if (detailsProc.running) {
        detailsProc.running = false
        root.loadingDetails = false
        root.lastError = strings.t("error.detailsFailed")
      }
    }
  }

  Timer {
    id: configWatchdog
    interval: 5000
    repeat: false
    onTriggered: if (saveConfigProc.running) saveConfigProc.running = false
  }

  Timer {
    id: pasteWatchdog
    interval: 3000
    repeat: false
    onTriggered: if (pasteProc.running) pasteProc.running = false
  }

  // ==================== HELPER PROCESSES ====================

  Process {
    id: statusProc
    property string buf: ""
    stdout: SplitParser { splitMarker: ""; onRead: function(c) { statusProc.buf += c } }
    onExited: function(code) {
      statusWatchdog.stop()
      var raw = statusProc.buf.trim()
      statusProc.buf = ""
      if (raw) {
        try {
          var d = JSON.parse(raw)
          if (code === 0 && d && d.ok) {
            root.statusLoaded = true
            root.hasMdblistKey = Boolean(d.hasMdblistKey)
            root.history = Model.toArray(d.history)
          }
        } catch (e) {}
      }
    }
  }

  Process {
    id: searchProc
    property string buf: ""
    property string activeQuery: ""
    stdout: SplitParser { splitMarker: ""; onRead: function(c) { searchProc.buf += c } }
    onExited: function(code) {
      searchWatchdog.stop()
      var raw = searchProc.buf.trim()
      var finishedQuery = searchProc.activeQuery
      searchProc.buf = ""

      if (root.queuedSearchQuery) {
        var nextQ = root.queuedSearchQuery
        root.queuedSearchQuery = ""
        root.runSearch(nextQ)
        return
      }

      root.searching = false
      if (finishedQuery !== root.searchQuery) return

      if (raw) {
        try {
          var d = JSON.parse(raw)
          if (code === 0 && d && d.ok) {
            root.searchResults = Model.toArray(d.results)
            root.lastError = ""
            return
          }
          if (d && d.error) {
            root.lastError = Model.truncateText(d.error, 140)
            return
          }
        } catch (e) {}
      }
      root.lastError = strings.t("error.searchFailed")
    }
  }

  Process {
    id: detailsProc
    property string buf: ""
    stdout: SplitParser { splitMarker: ""; onRead: function(c) { detailsProc.buf += c } }
    onExited: function(code) {
      detailsWatchdog.stop()
      var raw = detailsProc.buf.trim()
      detailsProc.buf = ""

      if (root.queuedDetailsId) {
        var nid = root.queuedDetailsId
        var ntype = root.queuedDetailsType
        var ntitle = root.queuedDetailsTitle
        var nforce = root.queuedDetailsForce
        root.queuedDetailsId = ""
        root.queuedDetailsTitle = ""
        root.queuedDetailsForce = false
        root.fetchDetails(nid, ntype, ntitle, nforce)
        return
      }

      root.loadingDetails = false
      if (raw) {
        try {
          var d = JSON.parse(raw)
          if (code === 0 && d && d.ok) {
            root.selectedTitle = d
            root.hasMdblistKey = Boolean(d.hasMdblistKey)
            if (d.history) root.history = Model.toArray(d.history)
            root.lastError = ""
            return
          }
          if (d && d.error) {
            root.lastError = Model.truncateText(d.error, 140)
            return
          }
        } catch (e) {}
      }
      root.lastError = strings.t("error.detailsFailed")
    }
  }

  Process {
    id: saveConfigProc
    property string buf: ""
    property string payload: ""
    property bool removing: false
    onRunningChanged: {
      if (running && payload) {
        write(payload)
        stdinEnabled = false
        payload = ""
      }
    }
    stdout: SplitParser { splitMarker: ""; onRead: function(c) { saveConfigProc.buf += c } }
    onExited: function(code) {
      configWatchdog.stop()
      var raw = saveConfigProc.buf.trim()
      saveConfigProc.buf = ""
      if (raw) {
        try {
          var d = JSON.parse(raw)
          if (code === 0 && d && d.ok) {
            root.hasMdblistKey = Boolean(d.hasMdblistKey)
            root._showToast(
              saveConfigProc.removing ? strings.t("toast.keyRemoved") : strings.t("toast.keySaved"),
              false
            )
            // Refresh currently viewed title with new key state immediately
            if (root.selectedTitle && root.selectedTitle.imdbId) {
              root.fetchDetails(root.selectedTitle.imdbId, root.selectedTitle.type || "movie", root.selectedTitle.title || "", true)
            }
            return
          }
          if (d && d.error) {
            root._showToast(d.error, true)
            return
          }
        } catch (e) {}
      }
      root._showToast(strings.t("error.saveFailed"), true)
    }
  }

  Process {
    id: clearHistProc
    property string buf: ""
    stdout: SplitParser { splitMarker: ""; onRead: function(c) { clearHistProc.buf += c } }
    onExited: function(code) {
      clearHistProc.buf = ""
      if (code === 0) {
        root.history = []
        root._showToast(strings.t("toast.historyCleared"), false)
      }
    }
  }

  Process {
    id: pasteProc
    property string buf: ""
    stdout: SplitParser { splitMarker: ""; onRead: function(c) { pasteProc.buf += c } }
    onExited: function(code) {
      pasteWatchdog.stop()
      var raw = pasteProc.buf.trim()
      pasteProc.buf = ""
      if (raw) {
        try {
          var d = JSON.parse(raw)
          if (code === 0 && d && d.ok && d.text) {
            panel.pastedKey = String(d.text)
            panel.pasteCounter += 1
            root._showToast(strings.t("toast.pasted"), false)
            return
          }
          if (d && d.error) {
            root._showToast(d.error, true)
            return
          }
        } catch (e) {}
      }
      root._showToast(strings.t("error.pasteFailed"), true)
    }
  }

  // ==================== TOP BAR BUTTON ====================
  WidgetButton {
    id: button
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    active: root.popupOpen
    fixedWidth: root.vertical ? -1 : Math.ceil(barIcon.width + Style.spaceReal(9))
    fixedHeight: root.vertical ? Math.ceil(barIcon.height + Style.spaceReal(7)) : -1
    tooltipText: {
      if (root.effSelected && root.effSelected.title) {
        var s = root.effSelected
        var line = strings.t("tooltip.lastTitle")
          .arg(String(s.title))
          .arg(String(s.year || ""))
          .arg(String(s.imdbRating || "—"))
        return Model.neutralizeMarkup(line + "\n" + strings.t("tooltip.hint"))
      }
      return Model.neutralizeMarkup(strings.t("tooltip.default") + "\n" + strings.t("tooltip.hint"))
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.settingsOpen = !root.settingsOpen
        if (!root.popupOpen) root.open()
      } else {
        if (root.popupOpen) {
          root.close()
        } else {
          root.settingsOpen = false
          root.open()
        }
      }
    }

    CineLensIcon {
      id: barIcon
      anchors.centerIn: parent
      width: Math.max(15, Math.round(Style.font.body + 2))
      height: width
      iconColor: root.popupOpen
        ? Commons.Color.accent
        : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
    }
  }

  // ==================== POPUP PANEL ====================
  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: panel.defaultFocusTarget
    contentWidth: popup.fittedContentWidth(Style.space(480))
    contentHeight: popup.fittedContentHeight(panel.implicitHeight)

    CinePanelContent {
      id: panel
      width: parent.width
      open: root.popupOpen
      strings: strings
      settingsOpen: root.settingsOpen
      hasMdblistKey: root.effHasKey
      country: root.country
      maxHistory: root.maxHistory

      searchQuery: root.searchQuery
      searchResults: root.effResults
      searching: root.searching
      dropdownOpen: root.dropdownOpen
      selectedTitle: root.effSelected
      loadingDetails: root.loadingDetails
      history: root.effHistory

      lastError: root.lastError
      toastText: root.toastText
      toastIsError: root.toastIsError

      onCloseRequested: root.close()
      onSettingsToggled: root.settingsOpen = !root.settingsOpen
      onSearchRequested: function(q) {
        root.dropdownOpen = true
        root.runSearch(q)
      }
      onSearchCleared: {
        root.dropdownOpen = false
        root.clearSearch()
      }
      onDropdownClosed: root.dropdownOpen = false
      onDetailsRequested: function(iid, kind, hint, force) {
        root.dropdownOpen = false
        root.fetchDetails(iid, kind, hint, force)
      }
      onCountrySelected: function(c) { root.setCountry(c) }
      onOpenWebRequested: function(u, lbl) { root.openWebUrl(u, lbl) }
      onSaveKeyRequested: function(k) { root.saveApiKey(k) }
      onClearHistoryRequested: root.clearHistory()
      onPasteRequested: root.requestPaste()
    }
  }
}
