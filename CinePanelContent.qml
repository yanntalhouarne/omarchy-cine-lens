import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CineModel.js" as Model

// CineLens popup panel:
//   - Auto-focused movie & TV search bar with live IMDb autocomplete dropdown
//   - Selected title hero card with Year, Movie Length (or TV seasons/ep length),
//     big clickable IMDb & Rotten Tomatoes rating cards, Metascore, genres, cast & plot
//   - Quick-access Recent lookups strip
//   - Optional Settings drawer for a free MDBList API key (zero keys needed by default)
Item {
  id: popup

  required property var strings
  property bool open: false
  property bool settingsOpen: false
  property bool hasMdblistKey: false
  property string country: "US"
  property int maxHistory: 8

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
  property string pastedKey: ""
  property int pasteCounter: 0

  signal closeRequested()
  signal settingsToggled()
  signal searchRequested(string query)
  signal searchCleared()
  signal dropdownClosed()
  signal detailsRequested(string imdbId, string titleType, string titleHint, bool force)
  signal countrySelected(string nextCountry)
  signal openWebRequested(string url, string label)
  signal saveKeyRequested(string apiKey)
  signal clearHistoryRequested()
  signal pasteRequested()

  implicitWidth: Style.space(480)
  implicitHeight: mainCol.implicitHeight
  readonly property alias defaultFocusTarget: searchInput

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Commons.Color.muted
  readonly property color accent: Commons.Color.accent
  readonly property color warnCol: Commons.Color.warning
  readonly property color critCol: Commons.Color.urgent
  readonly property color okCol: "#34d399"
  readonly property color imdbGold: "#f5c518"
  readonly property color cardBg: Qt.rgba(fg.r, fg.g, fg.b, 0.045)
  readonly property color cardBorder: Qt.rgba(fg.r, fg.g, fg.b, 0.11)

  readonly property bool isRtl: Qt.application.layoutDirection === Qt.RightToLeft
  readonly property var visibleHistory: {
    var arr = Model.toArray(popup.history)
    var cap = Math.max(0, Math.min(20, Number(popup.maxHistory) || 0))
    return cap > 0 ? arr.slice(0, cap) : []
  }

  property int highlightedIndex: 0
  property bool suppressDebounce: false
  property bool showKeyPlain: false

  function _cardRadius() {
    var cr = Style.cornerRadius
    if (cr <= 0) return Style.space(6)
    return Math.min(cr, Style.space(8))
  }

  function focusSearch(selectText) {
    if (popup.settingsOpen) return
    searchInput.forceActiveFocus()
    if (selectText && searchInput.text.length > 0) {
      searchInput.selectAll()
    }
  }

  function pickResult(item) {
    if (!item || !item.imdbId) return
    searchDebounce.stop()
    popup.suppressDebounce = true
    searchInput.text = String(item.title || "")
    popup.suppressDebounce = false
    popup.detailsRequested(String(item.imdbId), String(item.type || "movie"), String(item.title || ""), false)
  }

  function clearSearch() {
    searchDebounce.stop()
    popup.suppressDebounce = true
    searchInput.text = ""
    popup.suppressDebounce = false
    popup.highlightedIndex = 0
    popup.searchCleared()
    searchInput.forceActiveFocus()
  }

  function submitSearch(event) {
    var arr = Model.toArray(popup.searchResults)
    if (popup.dropdownOpen && arr.length > 0) {
      var idx = Math.max(0, Math.min(arr.length - 1, popup.highlightedIndex))
      popup.pickResult(arr[idx])
      event.accepted = true
      return
    }
    var q = searchInput.text.trim()
    if (q.length >= 2) {
      searchDebounce.stop()
      popup.searchRequested(q)
      event.accepted = true
    }
  }

  onOpenChanged: {
    if (open && !settingsOpen) {
      focusTimer.restart()
    }
  }

  onSettingsOpenChanged: {
    if (!settingsOpen && open) {
      focusTimer.restart()
    } else if (settingsOpen) {
      keyInput.forceActiveFocus()
    }
  }

  onSearchResultsChanged: {
    highlightedIndex = 0
  }

  onSearchQueryChanged: {
    if (searchInput.text !== searchQuery && !searchInput.activeFocus) {
      suppressDebounce = true
      searchInput.text = searchQuery
      suppressDebounce = false
    }
  }

  onPasteCounterChanged: {
    if (pastedKey) {
      keyInput.text = pastedKey
      pastedKey = ""
    }
  }

  Timer {
    id: focusTimer
    interval: 35
    repeat: false
    onTriggered: popup.focusSearch(true)
  }

  Timer {
    id: searchDebounce
    interval: 220
    repeat: false
    onTriggered: {
      var q = searchInput.text.trim()
      if (q.length >= 2) {
        popup.searchRequested(q)
      } else {
        popup.searchCleared()
      }
    }
  }

  ColumnLayout {
    id: mainCol
    width: parent.width
    spacing: Style.space(10)

    // ==================== HEADER ====================
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)

      CineLensIcon {
        Layout.preferredWidth: Style.space(18)
        Layout.preferredHeight: Style.space(18)
        iconColor: popup.accent
      }

      PlainText {
        text: popup.strings.t("plugin.name")
        color: popup.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.body + 1
        font.bold: true
      }

      Rectangle {
        visible: popup.hasMdblistKey && !popup.settingsOpen
        radius: Style.space(4)
        color: Qt.rgba(popup.okCol.r, popup.okCol.g, popup.okCol.b, 0.14)
        border.width: Style.spacing.hairline
        border.color: Qt.rgba(popup.okCol.r, popup.okCol.g, popup.okCol.b, 0.4)
        implicitWidth: mdbLbl.implicitWidth + Style.space(10)
        implicitHeight: Style.space(18)

        PlainText {
          id: mdbLbl
          anchors.centerIn: parent
          text: popup.strings.t("header.mdblistBadge")
          color: popup.okCol
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          font.bold: true
        }
      }

      Item { Layout.fillWidth: true }

      // Clear unmistakable Back pill when in Settings, or compact Settings gear otherwise
      Rectangle {
        id: settingsBtn
        radius: popup._cardRadius()
        color: {
          if (popup.settingsOpen) {
            return settingsMouse.containsMouse
              ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.28)
              : Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.16)
          }
          return settingsMouse.containsMouse ? Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.10) : "transparent"
        }
        border.width: popup.settingsOpen ? Style.spacing.hairline : 0
        border.color: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.55)
        implicitWidth: settingsBtnRow.implicitWidth + Style.space(popup.settingsOpen ? 14 : 10)
        implicitHeight: Style.space(26)

        RowLayout {
          id: settingsBtnRow
          anchors.centerIn: parent
          spacing: Style.space(5)

          PlainText {
            text: popup.settingsOpen ? (popup.isRtl ? "󰁔" : "󰁍") : "󰒓"
            color: popup.settingsOpen ? popup.accent : (settingsMouse.containsMouse ? popup.fg : popup.muted)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          PlainText {
            visible: popup.settingsOpen
            text: popup.strings.t("header.back")
            color: popup.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        MouseArea {
          id: settingsMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: popup.settingsToggled()
        }
      }
    }

    // ==================== MAIN SEARCH & RATINGS VIEW ====================
    ColumnLayout {
      Layout.fillWidth: true
      visible: !popup.settingsOpen
      spacing: Style.space(10)

      // Search Input Bar
      Rectangle {
        id: searchBox
        Layout.fillWidth: true
        implicitHeight: Style.space(38)
        radius: popup._cardRadius()
        color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, searchInput.activeFocus ? 0.08 : 0.05)
        border.width: searchInput.activeFocus ? Math.max(1, Style.spacing.hairline * 1.5) : Style.spacing.hairline
        border.color: searchInput.activeFocus
          ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.75)
          : popup.cardBorder

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(8)

          PlainText {
            text: "󰍉"
            color: (searchInput.activeFocus || popup.searching) ? popup.accent : popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.body + 1
          }

          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              visible: searchInput.text.length === 0
              text: popup.strings.t("search.placeholder")
              color: Qt.rgba(popup.muted.r, popup.muted.g, popup.muted.b, 0.8)
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }

            TextInput {
              id: searchInput
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              color: popup.fg
              selectionColor: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.35)
              selectedTextColor: popup.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              selectByMouse: true
              maximumLength: 64
              clip: true

              onTextEdited: {
                if (popup.suppressDebounce) return
                var q = text.trim()
                if (q.length >= 2) {
                  searchDebounce.restart()
                } else {
                  searchDebounce.stop()
                  popup.searchCleared()
                }
              }

              Keys.onDownPressed: function(event) {
                var arr = Model.toArray(popup.searchResults)
                if (popup.dropdownOpen && arr.length > 0) {
                  popup.highlightedIndex = (popup.highlightedIndex + 1) % arr.length
                  event.accepted = true
                }
              }

              Keys.onUpPressed: function(event) {
                var arr = Model.toArray(popup.searchResults)
                if (popup.dropdownOpen && arr.length > 0) {
                  popup.highlightedIndex = (popup.highlightedIndex - 1 + arr.length) % arr.length
                  event.accepted = true
                }
              }

              Keys.onReturnPressed: function(event) {
                popup.submitSearch(event)
              }

              Keys.onEnterPressed: function(event) {
                popup.submitSearch(event)
              }

              Keys.onEscapePressed: function(event) {
                if (popup.dropdownOpen) {
                  popup.dropdownClosed()
                  event.accepted = true
                } else if (text.length > 0) {
                  popup.clearSearch()
                  event.accepted = true
                } else {
                  popup.closeRequested()
                  event.accepted = true
                }
              }
            }
          }

          PlainText {
            visible: popup.searching
            text: popup.strings.t("search.searching")
            color: popup.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Rectangle {
            visible: searchInput.text.length > 0
            implicitWidth: Style.space(22)
            implicitHeight: Style.space(22)
            radius: Style.space(4)
            color: clearSearchMouse.containsMouse ? Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.12) : "transparent"

            PlainText {
              anchors.centerIn: parent
              text: "󰅖"
              color: clearSearchMouse.containsMouse ? popup.fg : popup.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            MouseArea {
              id: clearSearchMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.clearSearch()
            }
          }
        }
      }

      // Error Banner
      Rectangle {
        visible: popup.lastError.length > 0
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: Qt.rgba(popup.critCol.r, popup.critCol.g, popup.critCol.b, 0.14)
        border.width: Style.spacing.hairline
        border.color: Qt.rgba(popup.critCol.r, popup.critCol.g, popup.critCol.b, 0.45)
        implicitHeight: errTxt.implicitHeight + Style.space(14)

        PlainText {
          id: errTxt
          anchors.fill: parent
          anchors.margins: Style.space(7)
          text: popup.lastError
          color: popup.critCol
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }
      }

      // ==================== LIVE SEARCH RESULTS DROPDOWN ====================
      Rectangle {
        id: resultsCard
        visible: popup.dropdownOpen
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: popup.cardBg
        border.width: Style.spacing.hairline
        border.color: popup.cardBorder
        implicitHeight: resultsCol.implicitHeight + Style.space(8)

        ColumnLayout {
          id: resultsCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(4)
          spacing: Style.space(2)

          PlainText {
            visible: popup.searching && Model.toArray(popup.searchResults).length === 0
            Layout.fillWidth: true
            Layout.margins: Style.space(10)
            horizontalAlignment: Text.AlignHCenter
            text: popup.strings.t("search.searching")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          PlainText {
            visible: !popup.searching && Model.toArray(popup.searchResults).length === 0
            Layout.fillWidth: true
            Layout.margins: Style.space(10)
            horizontalAlignment: Text.AlignHCenter
            text: popup.strings.t("search.noResults")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: Model.toArray(popup.searchResults).slice(0, 6)

            delegate: Rectangle {
              id: resRow
              required property var modelData
              required property int index
              readonly property bool isCurrent: index === popup.highlightedIndex || rowMouse.containsMouse
              readonly property bool isSeries: modelData && modelData.type === "series"

              Layout.fillWidth: true
              radius: Style.space(5)
              color: isCurrent ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.14) : "transparent"
              border.width: index === popup.highlightedIndex ? Style.spacing.hairline : 0
              border.color: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.45)
              implicitHeight: resRowInner.implicitHeight + Style.space(10)

              RowLayout {
                id: resRowInner
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.topMargin: Style.space(5)
                anchors.bottomMargin: Style.space(5)
                spacing: Style.space(9)

                PlainText {
                  text: resRow.isSeries ? "󰔂" : "󰿎"
                  color: resRow.isCurrent ? popup.accent : popup.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body + 1
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(1)

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(6)

                    PlainText {
                      Layout.fillWidth: true
                      text: String(resRow.modelData.title || "")
                      color: popup.fg
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                      font.bold: true
                      elide: Text.ElideRight
                    }

                    PlainText {
                      visible: Boolean(resRow.modelData.year)
                      text: String(resRow.modelData.year || "")
                      color: popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                    }

                    Rectangle {
                      radius: Style.space(3)
                      color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.08)
                      implicitWidth: kindTag.implicitWidth + Style.space(8)
                      implicitHeight: Style.space(16)

                      PlainText {
                        id: kindTag
                        anchors.centerIn: parent
                        text: resRow.isSeries ? popup.strings.t("type.tv") : popup.strings.t("type.movie")
                        color: popup.muted
                        font.family: Style.font.family
                        font.pixelSize: Math.max(9, Style.font.caption - 1)
                        font.bold: true
                      }
                    }
                  }

                  PlainText {
                    visible: Boolean(resRow.modelData.cast)
                    Layout.fillWidth: true
                    text: String(resRow.modelData.cast || "")
                    color: popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: popup.highlightedIndex = resRow.index
                onClicked: popup.pickResult(resRow.modelData)
              }
            }
          }
        }
      }

      // ==================== LOADING DETAILS STATE ====================
      Rectangle {
        visible: popup.loadingDetails && !popup.dropdownOpen
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: popup.cardBg
        border.width: Style.spacing.hairline
        border.color: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.35)
        implicitHeight: Style.space(44)

        RowLayout {
          anchors.centerIn: parent
          spacing: Style.space(8)

          CineLensIcon {
            Layout.preferredWidth: Style.space(16)
            Layout.preferredHeight: Style.space(16)
            iconColor: popup.accent
          }

          PlainText {
            text: popup.strings.t("rating.loading")
            color: popup.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }
      }

      // ==================== SELECTED TITLE HERO CARD ====================
      Rectangle {
        id: heroCard
        visible: Boolean(popup.selectedTitle) && !popup.dropdownOpen
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: popup.cardBg
        border.width: Style.spacing.hairline
        border.color: popup.cardBorder
        implicitHeight: heroCol.implicitHeight + Style.space(22)

        readonly property var item: popup.selectedTitle || ({})
        readonly property bool isSeries: item.type === "series"
        readonly property int runtimeMin: Number(item.runtimeMin) || 0
        readonly property string runtimeFormatted: Model.formatRuntime(runtimeMin)
        readonly property int seasonsCount: Number(item.seasons) || 0
        readonly property bool hasRtCritics: item.rtCritics !== null && item.rtCritics !== undefined && item.rtCritics !== ""
        readonly property bool hasRtAudience: item.rtAudience !== null && item.rtAudience !== undefined && item.rtAudience !== ""
        readonly property bool hasMetascore: item.metascore !== null && item.metascore !== undefined && item.metascore !== ""
        readonly property string rtKind: Model.rtBadgeKind(item.rtCritics)
        readonly property color rtColor: Model.rtScoreColor(item.rtCritics, popup.muted)
        readonly property var genreList: Model.toArray(item.genres)
        readonly property var directorList: Model.toArray(item.directors)
        readonly property var castList: Model.toArray(item.cast)
        readonly property var streamProviders: Model.toArray(item.watchStream)
        readonly property var rentBuyProviders: Model.toArray(item.watchRentBuy)
        readonly property string itemCountry: String(item.country || popup.country || "US")

        ColumnLayout {
          id: heroCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(11)
          spacing: Style.space(10)

          // Title + optional Metascore badge
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(5)

              PlainText {
                Layout.fillWidth: true
                text: String(heroCard.item.title || "")
                color: popup.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.body + 4
                font.bold: true
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }

              // Key Facts Row: Year + Length (movies) or Seasons/Ep length (TV) + Type pill
              Flow {
                Layout.fillWidth: true
                spacing: Style.space(6)

                // Release Year Pill
                Rectangle {
                  visible: Boolean(heroCard.item.year)
                  radius: Style.space(4)
                  color: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.13)
                  border.width: Style.spacing.hairline
                  border.color: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.32)
                  implicitWidth: yearRow.implicitWidth + Style.space(12)
                  implicitHeight: Style.space(22)

                  Row {
                    id: yearRow
                    anchors.centerIn: parent
                    spacing: Style.space(4)

                    PlainText {
                      text: "󰃭"
                      color: popup.accent
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      anchors.verticalCenter: parent.verticalCenter
                    }
                    PlainText {
                      text: String(heroCard.item.year || "")
                      color: popup.fg
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }

                // Movie Length Pill (or Episode Length for TV Series)
                Rectangle {
                  visible: heroCard.runtimeMin > 0
                  radius: Style.space(4)
                  color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.08)
                  border.width: Style.spacing.hairline
                  border.color: popup.cardBorder
                  implicitWidth: lenRow.implicitWidth + Style.space(12)
                  implicitHeight: Style.space(22)

                  Row {
                    id: lenRow
                    anchors.centerIn: parent
                    spacing: Style.space(4)

                    PlainText {
                      text: "󰅐"
                      color: popup.accent
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      anchors.verticalCenter: parent.verticalCenter
                    }
                    PlainText {
                      text: {
                        if (heroCard.isSeries) {
                          return popup.strings.t("meta.perEp").arg(heroCard.runtimeFormatted)
                        }
                        if (heroCard.runtimeMin >= 60) {
                          return heroCard.runtimeFormatted + " (" + popup.strings.t("meta.minutes").arg(heroCard.runtimeMin) + ")"
                        }
                        return popup.strings.t("meta.minutes").arg(heroCard.runtimeMin)
                      }
                      color: popup.fg
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }

                // TV Seasons Pill
                Rectangle {
                  visible: heroCard.isSeries && heroCard.seasonsCount > 0
                  radius: Style.space(4)
                  color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.08)
                  border.width: Style.spacing.hairline
                  border.color: popup.cardBorder
                  implicitWidth: seasonLbl.implicitWidth + Style.space(12)
                  implicitHeight: Style.space(22)

                  PlainText {
                    id: seasonLbl
                    anchors.centerIn: parent
                    text: heroCard.seasonsCount === 1
                      ? popup.strings.t("meta.seasonsOne")
                      : popup.strings.t("meta.seasonsMany").arg(heroCard.seasonsCount)
                    color: popup.fg
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }
                }

                // Movie / TV Series Badge
                Rectangle {
                  radius: Style.space(4)
                  color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.05)
                  border.width: Style.spacing.hairline
                  border.color: popup.cardBorder
                  implicitWidth: typeRow.implicitWidth + Style.space(10)
                  implicitHeight: Style.space(22)

                  Row {
                    id: typeRow
                    anchors.centerIn: parent
                    spacing: Style.space(4)

                    PlainText {
                      text: heroCard.isSeries ? "󰔂" : "󰿎"
                      color: popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      anchors.verticalCenter: parent.verticalCenter
                    }
                    PlainText {
                      text: heroCard.isSeries ? popup.strings.t("type.series") : popup.strings.t("type.movie")
                      color: popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }
                }
              }
            }

            // Optional Metascore Square Badge
            Column {
              visible: heroCard.hasMetascore
              Layout.alignment: Qt.AlignTop
              spacing: Style.space(2)

              Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Style.space(32)
                height: Style.space(28)
                radius: Style.space(4)
                color: Model.metascoreColor(heroCard.item.metascore)

                PlainText {
                  anchors.centerIn: parent
                  text: String(heroCard.item.metascore)
                  color: "#ffffff"
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
              }

              PlainText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: popup.strings.t("meta.metascore")
                color: popup.muted
                font.family: Style.font.family
                font.pixelSize: Math.max(8, Style.font.caption - 2)
              }
            }
          }

          // ==================== BIG SIDE-BY-SIDE RATING CARDS ====================
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            // IMDb Rating Card
            Rectangle {
              id: imdbCard
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              implicitHeight: Style.space(66)
              radius: popup._cardRadius()
              color: imdbMouse.containsMouse
                ? Qt.rgba(popup.imdbGold.r, popup.imdbGold.g, popup.imdbGold.b, 0.14)
                : Qt.rgba(popup.imdbGold.r, popup.imdbGold.g, popup.imdbGold.b, 0.07)
              border.width: Style.spacing.hairline
              border.color: imdbMouse.containsMouse
                ? Qt.rgba(popup.imdbGold.r, popup.imdbGold.g, popup.imdbGold.b, 0.65)
                : Qt.rgba(popup.imdbGold.r, popup.imdbGold.g, popup.imdbGold.b, 0.28)

              RowLayout {
                anchors.fill: parent
                anchors.margins: Style.space(10)
                spacing: Style.space(10)

                RatingBadge {
                  kind: "imdb"
                  Layout.preferredWidth: Style.space(30)
                  Layout.preferredHeight: Style.space(30)
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(1)

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(3)

                    PlainText {
                      text: heroCard.item.imdbRating ? String(heroCard.item.imdbRating) : "—"
                      color: heroCard.item.imdbRating ? popup.imdbGold : popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body + 7
                      font.bold: true
                    }

                    PlainText {
                      visible: Boolean(heroCard.item.imdbRating)
                      text: "/10"
                      color: popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      Layout.alignment: Qt.AlignBaseline
                    }

                    Item { Layout.fillWidth: true }

                    PlainText {
                      text: "󰏌"
                      color: imdbMouse.containsMouse ? popup.imdbGold : popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      Layout.alignment: Qt.AlignTop
                    }
                  }

                  PlainText {
                    Layout.fillWidth: true
                    text: {
                      var base = popup.strings.t("rating.imdb")
                      var votes = Model.formatVotes(heroCard.item.imdbVotes)
                      return votes ? (base + " · " + popup.strings.t("rating.votes").arg(votes)) : base
                    }
                    color: popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }
              }

              MouseArea {
                id: imdbMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.openWebRequested(String(heroCard.item.imdbUrl || ""), "IMDb")
              }
            }

            // Rotten Tomatoes Rating Card
            Rectangle {
              id: rtCard
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              implicitHeight: Style.space(66)
              radius: popup._cardRadius()
              readonly property color tint: heroCard.hasRtCritics ? heroCard.rtColor : popup.muted
              color: rtMouse.containsMouse
                ? Qt.rgba(tint.r, tint.g, tint.b, 0.16)
                : Qt.rgba(tint.r, tint.g, tint.b, 0.08)
              border.width: Style.spacing.hairline
              border.color: rtMouse.containsMouse
                ? Qt.rgba(tint.r, tint.g, tint.b, 0.65)
                : Qt.rgba(tint.r, tint.g, tint.b, 0.30)

              RowLayout {
                anchors.fill: parent
                anchors.margins: Style.space(10)
                spacing: Style.space(10)

                RatingBadge {
                  kind: heroCard.rtKind
                  Layout.preferredWidth: Style.space(30)
                  Layout.preferredHeight: Style.space(30)
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(1)

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(3)

                    PlainText {
                      text: {
                        if (heroCard.hasRtCritics) return String(heroCard.item.rtCritics) + "%"
                        if (heroCard.hasRtAudience) return String(heroCard.item.rtAudience) + "%"
                        return "—"
                      }
                      color: heroCard.hasRtCritics ? heroCard.rtColor : (heroCard.hasRtAudience ? popup.fg : popup.muted)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body + 7
                      font.bold: true
                    }

                    Item { Layout.fillWidth: true }

                    PlainText {
                      text: "󰏌"
                      color: rtMouse.containsMouse ? rtCard.tint : popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      Layout.alignment: Qt.AlignTop
                    }
                  }

                  PlainText {
                    Layout.fillWidth: true
                    text: {
                      if (heroCard.hasRtCritics && heroCard.hasRtAudience) {
                        return popup.strings.t("rating.rtCritics") + " · " + popup.strings.t("rating.rtAudience").arg(heroCard.item.rtAudience)
                      }
                      if (heroCard.hasRtCritics) return popup.strings.t("rating.rtCritics")
                      if (heroCard.hasRtAudience) return popup.strings.t("rating.rtAudienceOnly")
                      return popup.strings.t("rating.rtOpen")
                    }
                    color: popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }
              }

              MouseArea {
                id: rtMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.openWebRequested(String(heroCard.item.rtUrl || ""), "Rotten Tomatoes")
              }
            }
          }

          // Subtle optional MDBList tip ONLY when RT score is unavailable & key not configured
          PlainText {
            visible: !heroCard.hasRtCritics && !heroCard.hasRtAudience && !popup.hasMdblistKey
            Layout.fillWidth: true
            text: popup.strings.t("rating.rtTip")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Math.max(10, Style.font.caption - 1)
            wrapMode: Text.WordWrap
          }

          // ==================== WHERE TO WATCH ====================
          Rectangle {
            id: watchBox
            Layout.fillWidth: true
            radius: Style.space(6)
            color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.03)
            border.width: Style.spacing.hairline
            border.color: popup.cardBorder
            implicitHeight: watchCol.implicitHeight + Style.space(16)

            ColumnLayout {
              id: watchCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(8)
              spacing: Style.space(6)

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(6)

                PlainText {
                  text: "󰐍"
                  color: popup.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }

                PlainText {
                  text: popup.strings.t("watch.title")
                  color: popup.fg
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Rectangle {
                  radius: Style.space(3)
                  color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.08)
                  implicitWidth: regTag.implicitWidth + Style.space(8)
                  implicitHeight: Style.space(15)

                  PlainText {
                    id: regTag
                    anchors.centerIn: parent
                    text: heroCard.itemCountry
                    color: popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Math.max(8, Style.font.caption - 2)
                    font.bold: true
                  }
                }

                Item { Layout.fillWidth: true }

                Item {
                  visible: Boolean(heroCard.item.justwatchUrl)
                  implicitWidth: jwRow.implicitWidth
                  implicitHeight: jwRow.implicitHeight

                  Row {
                    id: jwRow
                    spacing: Style.space(3)

                    PlainText {
                      text: popup.strings.t("watch.allOptions")
                      color: jwMouse.containsMouse ? popup.accent : popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Math.max(9, Style.font.caption - 1)
                      anchors.verticalCenter: parent.verticalCenter
                    }
                    PlainText {
                      text: "󰏌"
                      color: jwMouse.containsMouse ? popup.accent : popup.muted
                      font.family: Style.font.family
                      font.pixelSize: Math.max(9, Style.font.caption - 1)
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }

                  MouseArea {
                    id: jwMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: popup.openWebRequested(String(heroCard.item.justwatchUrl || ""), "JustWatch")
                  }
                }
              }

              // Subscription / Free Streaming Badges
              Flow {
                visible: heroCard.streamProviders.length > 0
                Layout.fillWidth: true
                spacing: Style.space(6)

                Repeater {
                  model: heroCard.streamProviders

                  delegate: StreamBadge {
                    required property var modelData
                    provider: modelData
                    freeLabel: popup.strings.t("watch.free")
                    themeAccent: popup.accent
                    themeFg: popup.fg
                    themeMuted: popup.muted
                    onClicked: popup.openWebRequested(String(modelData.url || ""), String(modelData.name || ""))
                  }
                }
              }

              // Rent / Buy Badges
              ColumnLayout {
                visible: heroCard.rentBuyProviders.length > 0
                Layout.fillWidth: true
                spacing: Style.space(4)

                PlainText {
                  text: popup.strings.t("watch.rentBuy")
                  color: popup.muted
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                }

                Flow {
                  Layout.fillWidth: true
                  spacing: Style.space(6)

                  Repeater {
                    model: heroCard.rentBuyProviders

                    delegate: StreamBadge {
                      required property var modelData
                      provider: modelData
                      freeLabel: popup.strings.t("watch.free")
                      themeAccent: popup.accent
                      themeFg: popup.fg
                      themeMuted: popup.muted
                      onClicked: popup.openWebRequested(String(modelData.url || ""), String(modelData.name || ""))
                    }
                  }
                }
              }

              // Fallback when no offers found in selected country
              PlainText {
                visible: heroCard.streamProviders.length === 0 && heroCard.rentBuyProviders.length === 0
                Layout.fillWidth: true
                text: popup.strings.t("watch.none").arg(heroCard.itemCountry)
                color: noWatchMouse.containsMouse ? popup.accent : popup.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap

                MouseArea {
                  id: noWatchMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: popup.openWebRequested(String(heroCard.item.justwatchUrl || ""), "JustWatch")
                }
              }
            }
          }

          // Genres Line
          PlainText {
            visible: heroCard.genreList.length > 0
            Layout.fillWidth: true
            text: heroCard.genreList.join("  ·  ")
            color: popup.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }

          // Synopsis
          PlainText {
            visible: Boolean(heroCard.item.plot)
            Layout.fillWidth: true
            text: String(heroCard.item.plot || "")
            color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.88)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
          }

          // Director & Cast
          ColumnLayout {
            visible: heroCard.directorList.length > 0 || heroCard.castList.length > 0
            Layout.fillWidth: true
            spacing: Style.space(2)

            PlainText {
              visible: heroCard.directorList.length > 0
              Layout.fillWidth: true
              text: popup.strings.t("meta.director") + ": " + heroCard.directorList.join(", ")
              color: popup.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            PlainText {
              visible: heroCard.castList.length > 0
              Layout.fillWidth: true
              text: popup.strings.t("meta.cast") + ": " + heroCard.castList.join(", ")
              color: popup.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }
      }

      // ==================== EMPTY WELCOME STATE ====================
      Rectangle {
        visible: !popup.selectedTitle && !popup.dropdownOpen && !popup.loadingDetails
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: popup.cardBg
        border.width: Style.spacing.hairline
        border.color: popup.cardBorder
        implicitHeight: emptyCol.implicitHeight + Style.space(28)

        ColumnLayout {
          id: emptyCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(16)
          spacing: Style.space(6)

          CineLensIcon {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Style.space(28)
            Layout.preferredHeight: Style.space(28)
            iconColor: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.85)
          }

          PlainText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: popup.strings.t("empty.title")
            color: popup.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          PlainText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: popup.strings.t("empty.subtitle")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
        }
      }

      // ==================== RECENT LOOKUPS STRIP ====================
      ColumnLayout {
        visible: popup.visibleHistory.length > 0 && !popup.dropdownOpen
        Layout.fillWidth: true
        spacing: Style.space(5)

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)

          PlainText {
            text: "󰋚"
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          PlainText {
            text: popup.strings.t("recent.title")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Item { Layout.fillWidth: true }

          Rectangle {
            radius: Style.space(4)
            color: clearHistMouse.containsMouse ? Qt.rgba(popup.critCol.r, popup.critCol.g, popup.critCol.b, 0.14) : "transparent"
            implicitWidth: clearHistRow.implicitWidth + Style.space(10)
            implicitHeight: Style.space(20)

            Row {
              id: clearHistRow
              anchors.centerIn: parent
              spacing: Style.space(4)

              PlainText {
                text: "󰧧"
                color: clearHistMouse.containsMouse ? popup.critCol : popup.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
              PlainText {
                text: popup.strings.t("recent.clear")
                color: clearHistMouse.containsMouse ? popup.critCol : popup.muted
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            MouseArea {
              id: clearHistMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.clearHistoryRequested()
            }
          }
        }

        Flickable {
          Layout.fillWidth: true
          Layout.preferredHeight: Math.min(histCol.implicitHeight, Style.space(136))
          contentWidth: width
          contentHeight: histCol.implicitHeight
          clip: true
          interactive: contentHeight > height

          ColumnLayout {
            id: histCol
            width: parent.width
            spacing: Style.space(3)

            Repeater {
              model: popup.visibleHistory

              delegate: Rectangle {
                id: hRow
                required property var modelData
                readonly property bool isActive: Boolean(popup.selectedTitle && popup.selectedTitle.imdbId === modelData.imdbId)
                readonly property bool isSeries: modelData && modelData.type === "series"
                readonly property bool hasRt: modelData && modelData.rtCritics !== null && modelData.rtCritics !== undefined && modelData.rtCritics !== ""
                readonly property string rtCol: Model.rtScoreColor(modelData ? modelData.rtCritics : null, popup.muted)

                Layout.fillWidth: true
                radius: Style.space(5)
                color: hMouse.containsMouse
                  ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.12)
                  : (isActive ? Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.06) : popup.cardBg)
                border.width: Style.spacing.hairline
                border.color: isActive ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.4) : popup.cardBorder
                implicitHeight: Style.space(30)

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(7)

                  PlainText {
                    text: hRow.isSeries ? "󰔂" : "󰿎"
                    color: hRow.isActive ? popup.accent : popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }

                  PlainText {
                    Layout.fillWidth: true
                    text: String(hRow.modelData.title || "")
                    color: popup.fg
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: hRow.isActive
                    elide: Text.ElideRight
                  }

                  PlainText {
                    visible: Boolean(hRow.modelData.year)
                    text: String(hRow.modelData.year || "")
                    color: popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }

                  PlainText {
                    visible: !hRow.isSeries && Number(hRow.modelData.runtimeMin) > 0
                    text: Model.formatRuntime(hRow.modelData.runtimeMin)
                    color: popup.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }

                  PlainText {
                    visible: Boolean(hRow.modelData.imdbRating)
                    text: "󰓎 " + String(hRow.modelData.imdbRating || "")
                    color: popup.imdbGold
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  PlainText {
                    visible: hRow.hasRt
                    text: String(hRow.modelData.rtCritics) + "%"
                    color: hRow.rtCol
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                MouseArea {
                  id: hMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: popup.detailsRequested(String(hRow.modelData.imdbId), String(hRow.modelData.type || "movie"), String(hRow.modelData.title || ""), false)
                }
              }
            }
          }
        }
      }
    }

    // ==================== OPTIONAL SETTINGS DRAWER ====================
    ColumnLayout {
      Layout.fillWidth: true
      visible: popup.settingsOpen
      spacing: Style.space(10)

      // Zero-key info callout
      Rectangle {
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: Qt.rgba(popup.okCol.r, popup.okCol.g, popup.okCol.b, 0.10)
        border.width: Style.spacing.hairline
        border.color: Qt.rgba(popup.okCol.r, popup.okCol.g, popup.okCol.b, 0.35)
        implicitHeight: zeroCol.implicitHeight + Style.space(18)

        ColumnLayout {
          id: zeroCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(9)
          spacing: Style.space(3)

          PlainText {
            Layout.fillWidth: true
            text: popup.strings.t("settings.zeroKeyTitle")
            color: popup.okCol
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          PlainText {
            Layout.fillWidth: true
            text: popup.strings.t("settings.zeroKeyBody")
            color: popup.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }

      // Streaming Region Selector Card
      Rectangle {
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: popup.cardBg
        border.width: Style.spacing.hairline
        border.color: popup.cardBorder
        implicitHeight: regionCol.implicitHeight + Style.space(20)

        ColumnLayout {
          id: regionCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(10)
          spacing: Style.space(7)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            PlainText {
              text: "󰇧"
              color: popup.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            PlainText {
              text: popup.strings.t("settings.regionTitle")
              color: popup.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Item { Layout.fillWidth: true }

            PlainText {
              text: popup.country
              color: popup.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          PlainText {
            Layout.fillWidth: true
            text: popup.strings.t("settings.regionSub")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Flow {
            Layout.fillWidth: true
            spacing: Style.space(5)

            Repeater {
              model: Model.SUPPORTED_COUNTRIES

              delegate: Rectangle {
                required property string modelData
                readonly property bool selected: modelData === popup.country
                radius: Style.space(4)
                color: selected
                  ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.22)
                  : (cMouse.containsMouse ? Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.10) : Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.04))
                border.width: Style.spacing.hairline
                border.color: selected ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.7) : popup.cardBorder
                implicitWidth: Style.space(38)
                implicitHeight: Style.space(24)

                PlainText {
                  anchors.centerIn: parent
                  text: modelData
                  color: selected ? popup.accent : popup.fg
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: selected
                }

                MouseArea {
                  id: cMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: if (!selected) popup.countrySelected(modelData)
                }
              }
            }
          }
        }
      }

      // Optional MDBList API Key Card
      Rectangle {
        Layout.fillWidth: true
        radius: popup._cardRadius()
        color: popup.cardBg
        border.width: Style.spacing.hairline
        border.color: popup.cardBorder
        implicitHeight: mdbCol.implicitHeight + Style.space(22)

        ColumnLayout {
          id: mdbCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(11)
          spacing: Style.space(9)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            PlainText {
              Layout.fillWidth: true
              text: popup.strings.t("settings.mdblistTitle")
              color: popup.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Rectangle {
              radius: Style.space(4)
              color: popup.hasMdblistKey
                ? Qt.rgba(popup.okCol.r, popup.okCol.g, popup.okCol.b, 0.14)
                : Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.08)
              border.width: Style.spacing.hairline
              border.color: popup.hasMdblistKey
                ? Qt.rgba(popup.okCol.r, popup.okCol.g, popup.okCol.b, 0.45)
                : popup.cardBorder
              implicitWidth: keyStatusLbl.implicitWidth + Style.space(12)
              implicitHeight: Style.space(20)

              PlainText {
                id: keyStatusLbl
                anchors.centerIn: parent
                text: popup.hasMdblistKey ? popup.strings.t("settings.statusSaved") : popup.strings.t("settings.statusOff")
                color: popup.hasMdblistKey ? popup.okCol : popup.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          PlainText {
            Layout.fillWidth: true
            text: popup.strings.t("settings.mdblistBody")
            color: popup.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          // Input + Show/Hide + Paste
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            Rectangle {
              Layout.fillWidth: true
              implicitHeight: Style.space(34)
              radius: Style.space(5)
              color: Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.06)
              border.width: Style.spacing.hairline
              border.color: keyInput.activeFocus
                ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.7)
                : popup.cardBorder

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(9)
                anchors.rightMargin: Style.space(9)
                visible: keyInput.text.length === 0
                text: popup.strings.t("settings.keyPlaceholder")
                color: Qt.rgba(popup.muted.r, popup.muted.g, popup.muted.b, 0.75)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }

              TextInput {
                id: keyInput
                anchors.fill: parent
                anchors.leftMargin: Style.space(9)
                anchors.rightMargin: Style.space(9)
                verticalAlignment: TextInput.AlignVCenter
                color: popup.fg
                selectionColor: Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.35)
                selectedTextColor: popup.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                echoMode: popup.showKeyPlain ? TextInput.Normal : TextInput.Password
                selectByMouse: true
                maximumLength: 96
                clip: true

                Keys.onReturnPressed: {
                  var k = keyInput.text.trim()
                  if (k) {
                    popup.saveKeyRequested(k)
                    keyInput.text = ""
                  }
                }
                Keys.onEscapePressed: popup.settingsToggled()
              }
            }

            Rectangle {
              radius: Style.space(5)
              color: eyeMouse.containsMouse ? Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.12) : Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.06)
              border.width: Style.spacing.hairline
              border.color: popup.cardBorder
              implicitWidth: eyeLbl.implicitWidth + Style.space(12)
              implicitHeight: Style.space(34)

              PlainText {
                id: eyeLbl
                anchors.centerIn: parent
                text: popup.showKeyPlain ? popup.strings.t("settings.hide") : popup.strings.t("settings.show")
                color: popup.fg
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }

              MouseArea {
                id: eyeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.showKeyPlain = !popup.showKeyPlain
              }
            }

            Rectangle {
              radius: Style.space(5)
              color: pasteMouse.containsMouse ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.2) : Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.06)
              border.width: Style.spacing.hairline
              border.color: pasteMouse.containsMouse ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.5) : popup.cardBorder
              implicitWidth: pasteRow.implicitWidth + Style.space(12)
              implicitHeight: Style.space(34)

              Row {
                id: pasteRow
                anchors.centerIn: parent
                spacing: Style.space(4)

                PlainText {
                  text: "󰆒"
                  color: popup.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }
                PlainText {
                  text: popup.strings.t("settings.paste")
                  color: popup.fg
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: pasteMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.pasteRequested()
              }
            }
          }

          // Action buttons row
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            Rectangle {
              radius: Style.space(5)
              color: getKeyMouse.containsMouse ? Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.12) : Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.06)
              border.width: Style.spacing.hairline
              border.color: popup.cardBorder
              implicitWidth: getKeyRow.implicitWidth + Style.space(14)
              implicitHeight: Style.space(32)

              Row {
                id: getKeyRow
                anchors.centerIn: parent
                spacing: Style.space(5)

                PlainText {
                  text: popup.strings.t("settings.getFreeKey")
                  color: popup.fg
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }
                PlainText {
                  text: "󰏌"
                  color: popup.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: getKeyMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.openWebRequested(Model.MDBLIST_PREFS_URL, "MDBList")
              }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
              visible: popup.hasMdblistKey
              radius: Style.space(5)
              color: rmKeyMouse.containsMouse ? Qt.rgba(popup.critCol.r, popup.critCol.g, popup.critCol.b, 0.24) : Qt.rgba(popup.critCol.r, popup.critCol.g, popup.critCol.b, 0.12)
              border.width: Style.spacing.hairline
              border.color: Qt.rgba(popup.critCol.r, popup.critCol.g, popup.critCol.b, 0.45)
              implicitWidth: rmKeyLbl.implicitWidth + Style.space(14)
              implicitHeight: Style.space(32)

              PlainText {
                id: rmKeyLbl
                anchors.centerIn: parent
                text: popup.strings.t("settings.clear")
                color: popup.critCol
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MouseArea {
                id: rmKeyMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  keyInput.text = ""
                  popup.saveKeyRequested("")
                }
              }
            }

            Rectangle {
              readonly property bool canSave: keyInput.text.trim().length > 0
              radius: Style.space(5)
              color: canSave
                ? (saveKeyMouse.containsMouse ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.34) : Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.22))
                : Qt.rgba(popup.fg.r, popup.fg.g, popup.fg.b, 0.05)
              border.width: Style.spacing.hairline
              border.color: canSave ? Qt.rgba(popup.accent.r, popup.accent.g, popup.accent.b, 0.65) : popup.cardBorder
              implicitWidth: saveKeyLbl.implicitWidth + Style.space(16)
              implicitHeight: Style.space(32)

              PlainText {
                id: saveKeyLbl
                anchors.centerIn: parent
                text: popup.strings.t("settings.save")
                color: parent.canSave ? popup.accent : popup.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              MouseArea {
                id: saveKeyMouse
                anchors.fill: parent
                enabled: parent.canSave
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  var k = keyInput.text.trim()
                  if (k) {
                    popup.saveKeyRequested(k)
                    keyInput.text = ""
                  }
                }
              }
            }
          }
        }
      }
    }

    // ==================== TOAST BANNER ====================
    Rectangle {
      visible: popup.toastText.length > 0
      Layout.fillWidth: true
      radius: popup._cardRadius()
      readonly property color tCol: popup.toastIsError ? popup.critCol : popup.okCol
      color: Qt.rgba(tCol.r, tCol.g, tCol.b, 0.14)
      border.width: Style.spacing.hairline
      border.color: Qt.rgba(tCol.r, tCol.g, tCol.b, 0.45)
      implicitHeight: toastLbl.implicitHeight + Style.space(12)

      PlainText {
        id: toastLbl
        anchors.fill: parent
        anchors.margins: Style.space(6)
        horizontalAlignment: Text.AlignHCenter
        text: popup.toastText
        color: parent.tCol
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        wrapMode: Text.WordWrap
      }
    }
  }
}
