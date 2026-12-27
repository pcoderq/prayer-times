import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: prayerPanel
  moduleName: "digordi.prayer-times"
  manageIpc: false

  property var hostWidget: null
  property var anchorItem: null
  readonly property var h: hostWidget

  property int cursorIndex: -1
  property bool showingOptions: false
  property bool viewingTomorrow: false
  property bool editingLocation: false
  property var locationSuggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  readonly property string geocoderUserAgent: "omarchy-shell (+https://github.com/omacom/omarchy)"
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function switchPanel(direction) {
    if (prayerPanel.bar && typeof prayerPanel.bar.switchPanelFrom === "function") {
      return prayerPanel.bar.switchPanelFrom(prayerPanel.hostWidget || prayerPanel, direction)
    }
    return false
  }

  function moveCursor(dy) {
    if (dy === 0 || prayerPanel.showingOptions || prayerPanel.viewingTomorrow || !prayerPanel.h || !prayerPanel.h.today) return
    var total = Model.NOTIFY_KEYS.length
    if (prayerPanel.cursorIndex < 0) {
      var nextIdx = Model.NOTIFY_KEYS.indexOf(prayerPanel.h.nextKey)
      prayerPanel.cursorIndex = nextIdx >= 0 ? nextIdx : 0
      return
    }
    prayerPanel.cursorIndex = Math.max(0, Math.min(total - 1, prayerPanel.cursorIndex + dy))
  }

  function activateCursor() {
    if (!prayerPanel.h || prayerPanel.showingOptions || prayerPanel.viewingTomorrow) return
    if (prayerPanel.cursorIndex < 0 || prayerPanel.cursorIndex >= Model.NOTIFY_KEYS.length) return
    prayerPanel.h.toggleNotify(Model.NOTIFY_KEYS[prayerPanel.cursorIndex])
  }

  function startEditingLocation() {
    prayerPanel.showingOptions = false
    prayerPanel.editingLocation = true
    prayerPanel.locationSuggestions = []
    prayerPanel.suggestionIndex = 0
    Qt.callLater(function() {
      var field = keyboardPanel.loadedContent ? keyboardPanel.loadedContent.locationField : null
      if (!field) return
      field.text = ""
      field.forceActiveFocus()
    })
  }

  function cancelEditingLocation() {
    geocodeDebounce.stop()
    prayerPanel.editingLocation = false
    prayerPanel.locationSuggestions = []
    prayerPanel.suggestionIndex = 0
    prayerPanel.geocodePendingQuery = ""
    Qt.callLater(function() {
      if (prayerPanel.opened && keyboardPanel.loadedContent) {
        keyboardPanel.loadedContent.forceActiveFocus()
      }
    })
  }

  function requestGeocode() {
    var field = keyboardPanel.loadedContent ? keyboardPanel.loadedContent.locationField : null
    if (!field || !prayerPanel.editingLocation) return
    var query = String(field.text || "").trim()
    if (query.length < 2) {
      prayerPanel.locationSuggestions = []
      prayerPanel.suggestionIndex = 0
      prayerPanel.geocodePendingQuery = ""
      return
    }
    prayerPanel.geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    prayerPanel.geocodeActiveQuery = prayerPanel.geocodePendingQuery
    if (prayerPanel.geocodeActiveQuery.length < 2) return
    var url = Model.geocodeUrl(prayerPanel.geocodeActiveQuery)
    geocodeProc.command = ["curl", "-fsS", "--max-time", "5", "--max-filesize", "65536", "-A", prayerPanel.geocoderUserAgent, url]
    geocodeProc.running = true
  }

  function selectSuggestion(idx) {
    if (!prayerPanel.h) return
    var choices = prayerPanel.locationSuggestions || []
    if (choices.length === 0) return
    var index = idx !== undefined ? idx : prayerPanel.suggestionIndex
    if (index < 0 || index >= choices.length) index = 0
    var chosen = choices[index]
    if (!chosen) return
    prayerPanel.h.saveLocation(chosen)
    prayerPanel.cancelEditingLocation()
  }

  onOpenedChanged: {
    if (opened) {
      prayerPanel.cursorIndex = -1
      prayerPanel.showingOptions = false
      prayerPanel.viewingTomorrow = false
      prayerPanel.editingLocation = false
      prayerPanel.locationSuggestions = []
      if (prayerPanel.h) prayerPanel.h.now = new Date()
      Qt.callLater(function() {
        if (keyboardPanel.loadedContent) keyboardPanel.loadedContent.forceActiveFocus()
      })
    } else {
      geocodeDebounce.stop()
      prayerPanel.editingLocation = false
      prayerPanel.locationSuggestions = []
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        prayerPanel.locationSuggestions = prayerPanel.editingLocation ? Model.parseGeocodingResults(text) : []
        prayerPanel.suggestionIndex = 0
        if (prayerPanel.editingLocation && prayerPanel.geocodePendingQuery !== prayerPanel.geocodeActiveQuery) {
          Qt.callLater(prayerPanel.startGeocode)
        }
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 250
    repeat: false
    onTriggered: prayerPanel.requestGeocode()
  }

  KeyboardPanel {
    id: keyboardPanel
    anchorItem: prayerPanel.anchorItem
    bar: prayerPanel.bar
    owner: prayerPanel.hostWidget || prayerPanel
    open: prayerPanel.opened
    focusTarget: keyboardPanel.loadedContent
    contentWidth: keyboardPanel.fittedContentWidth(Style.space(360))
    contentHeight: keyboardPanel.fittedContentHeight(keyboardPanel.loadedContentHeight, Style.space(580))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias locationField: locationField
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: prayerPanel.editingLocation || methodDropdown.popupOpen

      onMoveRequested: function(dx, dy) {
        prayerPanel.moveCursor(dy)
      }
      onActivateRequested: prayerPanel.activateCursor()
      onCloseRequested: {
        if (prayerPanel.showingOptions) prayerPanel.showingOptions = false
        else prayerPanel.close()
      }
      onTabRequested: function(direction) {
        prayerPanel.switchPanel(direction)
      }
      onTextKey: function(t) {
        if ((t === "r" || t === "R") && prayerPanel.h) {
          prayerPanel.h.refresh()
        } else if (t === "c" || t === "C") {
          prayerPanel.startEditingLocation()
        } else if (t === "o" || t === "O") {
          prayerPanel.showingOptions = !prayerPanel.showingOptions
          prayerPanel.editingLocation = false
        } else if (t === "t" || t === "T") {
          if (prayerPanel.h && prayerPanel.h.tomorrow) {
            prayerPanel.viewingTomorrow = !prayerPanel.viewingTomorrow
          }
        }
      }

      Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: scroller.width
          spacing: Style.spacing.panelGap

          // ---- World-Clock-inspired Hero Header
          Column {
            width: parent.width
            spacing: Style.space(6)

            PanelHero {
              id: hero
              width: parent.width
              foreground: prayerPanel.foreground
              fontFamily: prayerPanel.fontFamily
              title: (prayerPanel.h && prayerPanel.h.nextKey !== "")
                ? strings.t("prayer." + prayerPanel.h.nextKey)
                : strings.t("title")
              detail: (prayerPanel.h && prayerPanel.h.barTimeText !== "")
                ? prayerPanel.h.barTimeText
                : ""
              meta: {
                if (!prayerPanel.h) return ""
                if (prayerPanel.h.nextKey !== "" && prayerPanel.h.countdownText !== "") {
                  return prayerPanel.h.countdownText
                }
                if (prayerPanel.h.effectiveErrorText !== "") return prayerPanel.h.effectiveErrorText
                if (prayerPanel.h.loading) return strings.t("loading")
                return ""
              }
              iconComponent: Component {
                Text {
                  textFormat: Text.PlainText
                  text: "\u{F1827}"
                  color: (prayerPanel.h && prayerPanel.h.soon) ? prayerPanel.accent : prayerPanel.foreground
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.display
                }
              }
              trailingControl: Component {
                Row {
                  spacing: Style.space(2)

                  PanelActionButton {
                    iconText: "\u{F0493}"
                    tooltipText: strings.t("options.toggle")
                    foreground: prayerPanel.showingOptions ? prayerPanel.accent : hero.foreground
                    fontFamily: hero.fontFamily
                    onClicked: {
                      prayerPanel.showingOptions = !prayerPanel.showingOptions
                      if (prayerPanel.showingOptions) prayerPanel.editingLocation = false
                    }
                  }

                  PanelActionButton {
                    iconText: "\u{F0450}"
                    tooltipText: strings.t("refresh.tooltip")
                    foreground: hero.foreground
                    fontFamily: hero.fontFamily
                    onClicked: if (prayerPanel.h) prayerPanel.h.refresh()

                    RotationAnimator on rotation {
                      running: prayerPanel.h !== null && prayerPanel.h.loading && !Style.reduceMotion
                      from: 0; to: 360
                      duration: Style.duration(800)
                      loops: Animation.Infinite
                    }
                  }
                }
              }
            }

            // Clickable location & method caption (World Clock style)
            BorderSurface {
              id: locationBanner
              visible: prayerPanel.h !== null && prayerPanel.h.location !== null
              width: parent.width
              implicitHeight: bannerRow.implicitHeight + Style.space(8)
              radius: Style.cornerRadius
              color: bannerHover.hovered
                ? Style.hoverFillFor(prayerPanel.foreground, prayerPanel.accent)
                : Qt.alpha(prayerPanel.foreground, 0.04)
              borderSpec: bannerHover.hovered
                ? Border.controlSpec("hover-cursor", prayerPanel.foreground, prayerPanel.accent)
                : Border.none()

              RowLayout {
                id: bannerRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(6)

                Text {
                  textFormat: Text.PlainText
                  text: "\u{F034E}"
                  color: prayerPanel.accent
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: {
                    var loc = prayerPanel.h ? prayerPanel.h.locationLabel : ""
                    var method = prayerPanel.h ? prayerPanel.h.effectiveMethodName : ""
                    var label = loc && method ? (loc + " · " + method) : (loc || method)
                    return label.toUpperCase()
                  }
                  color: bannerHover.hovered ? prayerPanel.foreground : prayerPanel.dim
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  font.letterSpacing: 0.8
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  text: prayerPanel.editingLocation ? "\u{F0143}" : "\u{F0140}"
                  color: prayerPanel.dim
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              HoverHandler { id: bannerHover }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (prayerPanel.editingLocation) prayerPanel.cancelEditingLocation()
                  else prayerPanel.startEditingLocation()
                }
              }

              PanelToolTip {
                visible: bannerHover.hovered
                text: strings.t("location.change")
                fontFamily: prayerPanel.fontFamily
              }
            }
          }

          // ---- Inline City & Country Picker + Saved Cities
          Column {
            visible: prayerPanel.editingLocation
            width: parent.width
            spacing: Style.space(8)

            TextField {
              id: locationField
              width: parent.width
              trailingPadding: cancelLocationBtn.width + Style.space(8)
              placeholderText: strings.t("location.search")
              foreground: prayerPanel.foreground
              font.family: prayerPanel.fontFamily

              onTextChanged: if (prayerPanel.editingLocation) geocodeDebounce.restart()

              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                  prayerPanel.cancelEditingLocation()
                  event.accepted = true
                } else if (event.key === Qt.Key_Down) {
                  if (prayerPanel.suggestionIndex < prayerPanel.locationSuggestions.length - 1) {
                    prayerPanel.suggestionIndex++
                  }
                  event.accepted = true
                } else if (event.key === Qt.Key_Up) {
                  if (prayerPanel.suggestionIndex > 0) {
                    prayerPanel.suggestionIndex--
                  }
                  event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                  prayerPanel.selectSuggestion(prayerPanel.suggestionIndex)
                  event.accepted = true
                }
              }

              PanelActionButton {
                id: cancelLocationBtn
                anchors.right: parent.right
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                iconText: "✕"
                fontSize: Style.font.bodySmall
                tooltipText: strings.t("location.cancel")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
                onClicked: prayerPanel.cancelEditingLocation()
              }
            }

            // Saved / recent cities quick-switch chips
            Flow {
              visible: prayerPanel.locationSuggestions.length === 0 && prayerPanel.h !== null && prayerPanel.h.savedCities.length > 0
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: prayerPanel.h ? prayerPanel.h.savedCities : []

                delegate: BorderSurface {
                  required property var modelData
                  readonly property bool isCurrent: prayerPanel.h && prayerPanel.h.location && prayerPanel.h.location.name === modelData.name
                  implicitWidth: savedRow.implicitWidth + Style.space(12)
                  implicitHeight: savedRow.implicitHeight + Style.space(6)
                  radius: Style.cornerRadius
                  color: chipMouse.containsMouse
                    ? Style.hoverFillFor(prayerPanel.foreground, prayerPanel.accent)
                    : (isCurrent ? Style.selectedFillFor(prayerPanel.foreground, prayerPanel.accent) : Qt.alpha(prayerPanel.foreground, 0.06))
                  borderSpec: isCurrent
                    ? Border.controlSpec("selected", prayerPanel.foreground, prayerPanel.accent)
                    : Border.none()

                  Row {
                    id: savedRow
                    anchors.centerIn: parent
                    spacing: Style.space(4)

                    Text {
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: prayerPanel.foreground
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: isCurrent
                    }
                  }

                  MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      if (prayerPanel.h) prayerPanel.h.saveLocation(modelData)
                      prayerPanel.cancelEditingLocation()
                    }
                  }
                }
              }
            }

            Column {
              visible: prayerPanel.locationSuggestions.length > 0
              width: parent.width
              spacing: Style.space(2)

              Repeater {
                model: prayerPanel.locationSuggestions

                delegate: CursorSurface {
                  required property var modelData
                  required property int index
                  width: parent.width
                  implicitHeight: sugRow.implicitHeight + Style.spacing.rowPaddingX
                  hasCursor: index === prayerPanel.suggestionIndex
                  foreground: prayerPanel.foreground
                  accent: prayerPanel.accent

                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: prayerPanel.suggestionIndex = index
                    onClicked: prayerPanel.selectSuggestion(index)
                  }

                  RowLayout {
                    id: sugRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: prayerPanel.foreground
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: true
                    }

                    Text {
                      Layout.fillWidth: true
                      visible: modelData.description !== ""
                      textFormat: Text.PlainText
                      text: modelData.description
                      color: prayerPanel.dim
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      elide: Text.ElideRight
                    }
                  }
                }
              }
            }
          }

          // ---- Options View
          Column {
            visible: prayerPanel.showingOptions
            width: parent.width
            spacing: Style.spacing.panelGap

            PanelSeparator {
              foreground: prayerPanel.foreground
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                text: strings.t("options.method")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
              }

              Dropdown {
                id: methodDropdown
                width: parent.width
                showLabel: false
                options: Model.VALID_METHODS
                value: prayerPanel.h ? prayerPanel.h.methodId : "auto"
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent
                fontFamily: prayerPanel.fontFamily
                onChanged: function(val) {
                  if (prayerPanel.h) prayerPanel.h.save("methodId", val)
                }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                text: strings.t("options.asrSchool")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
              }

              ButtonGroup {
                options: [
                  { value: "0", label: strings.t("options.asrStandard") },
                  { value: "1", label: strings.t("options.asrHanafi") }
                ]
                value: prayerPanel.h ? String(prayerPanel.h.asrSchool) : "0"
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent
                fontFamily: prayerPanel.fontFamily
                onChanged: function(val) {
                  if (prayerPanel.h) prayerPanel.h.save("asrSchool", val)
                }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                text: strings.t("options.timeFormat")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
              }

              ButtonGroup {
                options: [
                  { value: "24", label: strings.t("options.24h") },
                  { value: "12", label: strings.t("options.12h") }
                ]
                value: (prayerPanel.h && !prayerPanel.h.hour24) ? "12" : "24"
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent
                fontFamily: prayerPanel.fontFamily
                onChanged: function(val) {
                  if (prayerPanel.h) prayerPanel.h.save("hour24", val === "24")
                }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                text: strings.t("options.barStyle")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
              }

              ButtonGroup {
                options: [
                  { value: "name-time", label: strings.t("options.barNameTime") },
                  { value: "name-countdown", label: strings.t("options.barNameEta") },
                  { value: "countdown", label: strings.t("options.barEta") },
                  { value: "icon", label: strings.t("options.barIcon") }
                ]
                value: prayerPanel.h ? prayerPanel.h.barStyle : "name-time"
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent
                fontFamily: prayerPanel.fontFamily
                onChanged: function(val) {
                  if (prayerPanel.h) prayerPanel.h.save("barStyle", val)
                }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                text: strings.t("options.preAlert")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
              }

              ButtonGroup {
                options: [
                  { value: "0", label: strings.t("options.off") },
                  { value: "5", label: "5m" },
                  { value: "10", label: "10m" },
                  { value: "15", label: "15m" }
                ]
                value: prayerPanel.h ? String(prayerPanel.h.preAlertMinutes) : "10"
                foreground: prayerPanel.foreground
                accent: prayerPanel.accent
                fontFamily: prayerPanel.fontFamily
                onChanged: function(val) {
                  if (prayerPanel.h) prayerPanel.h.save("preAlertMinutes", parseInt(val, 10))
                }
              }

              RowLayout {
                visible: prayerPanel.h !== null && prayerPanel.h.preAlertMinutes > 0
                width: parent.width
                spacing: Style.space(8)

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: strings.t("options.preAlertNotify")
                  color: prayerPanel.foreground
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                ToggleSwitch {
                  checked: prayerPanel.h ? prayerPanel.h.preAlertNotify : false
                  foreground: prayerPanel.foreground
                  onToggled: if (prayerPanel.h) prayerPanel.h.save("preAlertNotify", !prayerPanel.h.preAlertNotify)
                }
              }
            }
          }

          // ---- Progress Bar (Schedule View)
          Column {
            visible: !prayerPanel.showingOptions && prayerPanel.h !== null && prayerPanel.h.today !== null && prayerPanel.h.nextKey !== ""
            width: parent.width
            spacing: Style.space(6)

            Rectangle {
              width: parent.width
              height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
              radius: height / 2
              color: Qt.alpha(prayerPanel.foreground, 0.15)

              Rectangle {
                width: Math.max(parent.height, parent.width * (prayerPanel.h ? prayerPanel.h.progress : 0))
                height: parent.height
                radius: height / 2
                color: (prayerPanel.h && prayerPanel.h.soon) ? prayerPanel.accent : prayerPanel.foreground

                Behavior on width {
                  NumberAnimation {
                    duration: Style.duration(160)
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Style.easeOut
                  }
                }
              }
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(prevCaption.implicitHeight, nextCaption.implicitHeight)

              Text {
                id: prevCaption
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: (prayerPanel.h && prayerPanel.h.prevKey !== "")
                  ? strings.t("prayer." + prayerPanel.h.prevKey)
                  : ""
                color: prayerPanel.dim
                font.family: prayerPanel.fontFamily
                font.pixelSize: Style.font.caption
              }

              Text {
                id: nextCaption
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: (prayerPanel.h && prayerPanel.h.nextKey !== "")
                  ? strings.t("prayer." + prayerPanel.h.nextKey)
                  : ""
                color: prayerPanel.dim
                font.family: prayerPanel.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          PanelSeparator {
            visible: !prayerPanel.showingOptions && prayerPanel.h !== null && prayerPanel.h.today !== null
            foreground: prayerPanel.foreground
          }

          // ---- Schedule View (Today / Tomorrow)
          Column {
            visible: !prayerPanel.showingOptions && prayerPanel.h !== null && prayerPanel.h.today !== null
            width: parent.width
            spacing: Style.space(8)

            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              PanelSectionHeader {
                Layout.fillWidth: true
                text: {
                  if (prayerPanel.viewingTomorrow) {
                    var tHijri = (prayerPanel.h && prayerPanel.h.tomorrow && prayerPanel.h.tomorrow.hijri)
                      ? strings.t("hijri").arg(prayerPanel.h.tomorrow.hijri.day)
                        .arg(Commons.I18n.rightToLeft ? (prayerPanel.h.tomorrow.hijri.monthAr || prayerPanel.h.tomorrow.hijri.monthEn) : (prayerPanel.h.tomorrow.hijri.monthEn || prayerPanel.h.tomorrow.hijri.monthAr))
                        .arg(prayerPanel.h.tomorrow.hijri.year)
                      : ""
                    return tHijri ? strings.t("section.tomorrow").arg(tHijri) : strings.t("section.tomorrow.plain")
                  }
                  return (prayerPanel.h && prayerPanel.h.hijriLine !== "")
                    ? strings.t("section.today").arg(prayerPanel.h.hijriLine)
                    : strings.t("section.today.plain")
                }
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
              }

              BorderSurface {
                visible: prayerPanel.h !== null && prayerPanel.h.tomorrow !== null
                implicitWidth: daySwitchText.implicitWidth + Style.space(12)
                implicitHeight: daySwitchText.implicitHeight + Style.space(4)
                radius: Style.cornerRadius
                color: daySwitchMouse.containsMouse
                  ? Style.hoverFillFor(prayerPanel.foreground, prayerPanel.accent)
                  : (prayerPanel.viewingTomorrow ? Style.selectedFillFor(prayerPanel.foreground, prayerPanel.accent) : "transparent")
                borderSpec: Border.controlSpec(prayerPanel.viewingTomorrow ? "selected" : "normal", prayerPanel.foreground, prayerPanel.accent)

                Text {
                  id: daySwitchText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: prayerPanel.viewingTomorrow ? strings.t("day.today") : strings.t("day.tomorrow")
                  color: prayerPanel.foreground
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: prayerPanel.viewingTomorrow
                }

                MouseArea {
                  id: daySwitchMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: prayerPanel.viewingTomorrow = !prayerPanel.viewingTomorrow
                }
              }
            }

            Column {
              id: rowsColumn
              width: parent.width
              spacing: Style.spacing.md

              Repeater {
                model: Model.DISPLAY_KEYS

                delegate: CursorSurface {
                  id: rowSurface
                  required property string modelData
                  readonly property int notifyIdx: Model.NOTIFY_KEYS.indexOf(modelData)
                  readonly property bool isNotifiable: notifyIdx >= 0
                  readonly property var activeDayData: prayerPanel.viewingTomorrow
                    ? (prayerPanel.h ? prayerPanel.h.tomorrow : null)
                    : (prayerPanel.h ? prayerPanel.h.today : null)
                  readonly property bool isNext: prayerPanel.h !== null
                    && prayerPanel.h.nextKey === modelData
                    && (prayerPanel.viewingTomorrow ? prayerPanel.h.nextIsTomorrow : !prayerPanel.h.nextIsTomorrow)
                  readonly property bool notifyOn: isNotifiable && prayerPanel.h !== null && prayerPanel.h.isNotifyEnabled(modelData)
                  readonly property string rawTime: activeDayData ? (activeDayData[modelData] || "") : ""

                  width: rowsColumn.width
                  implicitHeight: rowLayout.implicitHeight + Style.spacing.rowPaddingX
                  hasCursor: isNotifiable && !prayerPanel.editingLocation && !prayerPanel.viewingTomorrow && prayerPanel.cursorIndex === notifyIdx
                  current: isNext
                  foreground: prayerPanel.foreground
                  accent: prayerPanel.accent
                  opacity: isNotifiable ? 1.0 : 0.6

                  MouseArea {
                    anchors.fill: parent
                    visible: rowSurface.isNotifiable
                    enabled: rowSurface.isNotifiable
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: if (!prayerPanel.editingLocation && !prayerPanel.viewingTomorrow) prayerPanel.cursorIndex = rowSurface.notifyIdx
                    onExited: if (prayerPanel.cursorIndex === rowSurface.notifyIdx) prayerPanel.cursorIndex = -1
                    onClicked: if (prayerPanel.h) prayerPanel.h.toggleNotify(rowSurface.modelData)
                  }

                  RowLayout {
                    id: rowLayout
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(8)

                    ColumnLayout {
                      Layout.fillWidth: true
                      spacing: Style.space(1)

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: strings.t("prayer." + rowSurface.modelData)
                        color: prayerPanel.foreground
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.body
                        font.bold: rowSurface.isNext
                        elide: Text.ElideRight
                      }

                      Text {
                        Layout.fillWidth: true
                        visible: rowSurface.isNext && prayerPanel.h !== null && prayerPanel.h.countdownText !== ""
                        textFormat: Text.PlainText
                        text: prayerPanel.h ? prayerPanel.h.countdownText : ""
                        color: prayerPanel.dim
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: prayerPanel.h ? prayerPanel.h.formatClockString(rowSurface.rawTime) : ""
                      color: prayerPanel.foreground
                      font.family: prayerPanel.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: rowSurface.isNext
                      Layout.alignment: Qt.AlignVCenter
                    }

                    Item {
                      Layout.preferredWidth: Style.space(22)
                      Layout.preferredHeight: Style.space(22)
                      Layout.alignment: Qt.AlignVCenter

                      Text {
                        visible: rowSurface.isNotifiable
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: rowSurface.notifyOn ? "\u{F009A}" : "\u{F009B}"
                        color: prayerPanel.foreground
                        opacity: rowSurface.notifyOn ? 0.9 : 0.35
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.icon

                        Behavior on opacity {
                          NumberAnimation {
                            duration: Style.duration(140)
                            easing.type: Easing.OutCubic
                          }
                        }
                      }

                      HoverHandler {
                        id: bellHover
                        enabled: rowSurface.isNotifiable
                      }

                      PanelToolTip {
                        visible: rowSurface.isNotifiable && bellHover.hovered
                        text: rowSurface.notifyOn ? strings.t("notify.on") : strings.t("notify.off")
                        fontFamily: prayerPanel.fontFamily
                      }
                    }
                  }
                }
              }
            }
          }

          Text {
            visible: prayerPanel.h !== null && prayerPanel.h.today !== null && prayerPanel.h.effectiveErrorText !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: prayerPanel.h ? prayerPanel.h.effectiveErrorText : ""
            color: prayerPanel.urgent
            font.family: prayerPanel.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          Text {
            visible: prayerPanel.h !== null && prayerPanel.h.today !== null
            width: parent.width
            textFormat: Text.PlainText
            text: prayerPanel.showingOptions ? strings.t("hint.options") : strings.t("hint")
            color: prayerPanel.dim
            font.family: prayerPanel.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }
}
