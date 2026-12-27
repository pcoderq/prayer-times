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
  // Interactive timeline scrub (-1 = live now, 0..1439 = scrubbed minute of day)
  property int scrubMinutes: -1

  readonly property string geocoderUserAgent: "omarchy-shell (+https://github.com/omacom/omarchy)"
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color fainter: Qt.darker(foreground, 2.1)
  readonly property color daylightDot: "#E5C736"
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int currentMinutesOfDay: {
    if (!prayerPanel.h) return 0
    var p = Model.zoneParts(prayerPanel.h.now.getTime(), prayerPanel.h.tzOffsetMinutes)
    return p.hours * 60 + p.minutes
  }
  readonly property int activeRefMinutes: prayerPanel.scrubMinutes >= 0
    ? prayerPanel.scrubMinutes
    : prayerPanel.currentMinutesOfDay
  readonly property bool isDayNow: prayerPanel.h && prayerPanel.h.today
    ? Model.isDaytime(prayerPanel.h.today, prayerPanel.h.now, prayerPanel.h.tzOffsetMinutes)
    : true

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

  function formatDelta(deltaMin) {
    var absMin = Math.abs(Math.round(deltaMin))
    if (absMin === 0) return strings.t("countdown.now")
    var h = Math.floor(absMin / 60)
    var m = absMin % 60
    if (deltaMin > 0) {
      if (h > 0) {
        return strings.t("delta.in.hm")
          .arg(Commons.I18n.formatNumber(h))
          .arg(Commons.I18n.formatNumber(m))
      }
      return strings.t("delta.in.m").arg(Commons.I18n.formatNumber(m))
    }
    if (h > 0) {
      return strings.t("delta.ago.hm")
        .arg(Commons.I18n.formatNumber(h))
        .arg(Commons.I18n.formatNumber(m))
    }
    return strings.t("delta.ago.m").arg(Commons.I18n.formatNumber(m))
  }

  function formatMinutesClock(mins) {
    var clamped = Math.max(0, Math.min(1439, Math.round(mins)))
    var h = Math.floor(clamped / 60)
    var m = clamped % 60
    var hhmm = (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m
    return prayerPanel.h ? prayerPanel.h.formatClockString(hhmm) : hhmm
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
      prayerPanel.scrubMinutes = -1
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
      prayerPanel.scrubMinutes = -1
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
    contentHeight: keyboardPanel.fittedContentHeight(keyboardPanel.loadedContentHeight, Style.space(620))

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

          // ---- World Clock-style Centered Hero Header (Sun / Moon)
          Item {
            id: heroBlock
            width: parent.width
            implicitHeight: heroCenter.implicitHeight

            Column {
              id: heroCenter
              width: parent.width
              spacing: Style.space(4)

              Text {
                id: heroCaption
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: {
                  if (!prayerPanel.h) return ""
                  var city = prayerPanel.h.location ? prayerPanel.h.location.name : ""
                  var clock = prayerPanel.scrubMinutes >= 0
                    ? prayerPanel.formatMinutesClock(prayerPanel.scrubMinutes)
                    : prayerPanel.h.formatTime(prayerPanel.h.now)
                  if (prayerPanel.scrubMinutes >= 0) {
                    return strings.t("hero.scrubbing").arg(clock).arg(city)
                  }
                  if (prayerPanel.h.hijriLine !== "" && city !== "") {
                    return strings.t("hero.caption.hijri").arg(clock).arg(city).arg(prayerPanel.h.hijriLine)
                  }
                  if (city !== "") return strings.t("hero.caption").arg(clock).arg(city)
                  return strings.t("title")
                }
                color: prayerPanel.scrubMinutes >= 0
                  ? prayerPanel.accent
                  : (captionHover.hovered ? prayerPanel.foreground : prayerPanel.dim)
                font.family: prayerPanel.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight

                HoverHandler { id: captionHover }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (prayerPanel.editingLocation) prayerPanel.cancelEditingLocation()
                    else prayerPanel.startEditingLocation()
                  }
                }
              }

              Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(10)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: strings.t("hero.word1")
                  color: prayerPanel.foreground
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.title
                  font.bold: true
                }

                // Dynamic Sun (daytime) or Crescent Moon (nighttime)
                Item {
                  anchors.verticalCenter: parent.verticalCenter
                  implicitWidth: Math.round(Style.font.display * 1.25)
                  implicitHeight: Math.round(Style.font.display * 1.25)

                  Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height
                    radius: width / 2
                    color: prayerPanel.isDayNow
                      ? Qt.alpha(prayerPanel.daylightDot, 0.14)
                      : Qt.alpha(prayerPanel.foreground, 0.08)
                  }

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: prayerPanel.isDayNow ? "\u{F0599}" : "\u{F0594}"
                    color: prayerPanel.isDayNow ? prayerPanel.daylightDot : prayerPanel.foreground
                    font.family: prayerPanel.fontFamily
                    font.pixelSize: Style.font.display
                  }
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: strings.t("hero.word2")
                  color: prayerPanel.foreground
                  font.family: prayerPanel.fontFamily
                  font.pixelSize: Style.font.title
                  font.bold: true
                }
              }
            }

            // Compact top-right utility actions (Tomorrow, Options, Refresh)
            Row {
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              spacing: Style.space(1)
              opacity: utilityHover.hovered || prayerPanel.showingOptions || prayerPanel.viewingTomorrow ? 1.0 : 0.65

              Behavior on opacity {
                NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
              }

              HoverHandler { id: utilityHover }

              PanelActionButton {
                visible: prayerPanel.h !== null && prayerPanel.h.tomorrow !== null && !prayerPanel.showingOptions
                iconText: "\u{F00ED}"
                tooltipText: prayerPanel.viewingTomorrow ? strings.t("day.today") : strings.t("day.tomorrow")
                foreground: prayerPanel.viewingTomorrow ? prayerPanel.accent : prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
                onClicked: prayerPanel.viewingTomorrow = !prayerPanel.viewingTomorrow
              }

              PanelActionButton {
                iconText: "\u{F0493}"
                tooltipText: strings.t("options.toggle")
                foreground: prayerPanel.showingOptions ? prayerPanel.accent : prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
                onClicked: {
                  prayerPanel.showingOptions = !prayerPanel.showingOptions
                  if (prayerPanel.showingOptions) prayerPanel.editingLocation = false
                }
              }

              PanelActionButton {
                iconText: "\u{F0450}"
                tooltipText: strings.t("refresh.tooltip")
                foreground: prayerPanel.foreground
                fontFamily: prayerPanel.fontFamily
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

          // ---- World-Clock-style Prayer Cards (Fajr .. Isha)
          Column {
            id: cardsColumn
            visible: !prayerPanel.showingOptions && prayerPanel.h !== null && prayerPanel.h.today !== null
            width: parent.width
            spacing: Style.spacing.md

            Repeater {
              model: Model.DISPLAY_KEYS

              delegate: Rectangle {
                id: prayerCard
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
                readonly property bool isDaytimePrayer: modelData === "Sunrise" || modelData === "Dhuhr" || modelData === "Asr"
                readonly property int deltaMin: Model.relativeDeltaMinutes(
                  rawTime,
                  prayerPanel.activeRefMinutes,
                  prayerPanel.viewingTomorrow
                )
                readonly property real prayerFrac: Model.dayFraction(rawTime)
                readonly property real riseFrac: activeDayData ? Model.dayFraction(activeDayData.Sunrise) : 0.25
                readonly property real setFrac: activeDayData ? Model.dayFraction(activeDayData.Maghrib) : 0.75
                readonly property real refFrac: Math.max(0, Math.min(1, prayerPanel.activeRefMinutes / 1440))
                readonly property bool picked: isNotifiable && !prayerPanel.editingLocation && !prayerPanel.viewingTomorrow && prayerPanel.cursorIndex === notifyIdx
                readonly property real baseFill: isNext ? 0.11 : (isDaytimePrayer ? 0.07 : 0.038)
                readonly property real fillAlpha: (cardHover.hovered || picked) ? baseFill + 0.045 : baseFill
                readonly property int pad: Style.space(14)

                width: cardsColumn.width
                implicitHeight: cardInner.implicitHeight + pad * 2
                radius: Style.cornerRadius
                color: Util.mix(Commons.Color.popups.background, prayerPanel.foreground, fillAlpha)
                border.width: isNext || picked ? 1 : 0
                border.color: picked
                  ? prayerPanel.accent
                  : (isNext ? Qt.alpha(prayerPanel.accent, 0.45) : "transparent")
                opacity: isNotifiable ? 1.0 : 0.75

                Behavior on color {
                  ColorAnimation { duration: Style.duration(120) }
                }

                HoverHandler { id: cardHover }

                MouseArea {
                  anchors.fill: parent
                  enabled: prayerCard.isNotifiable
                  hoverEnabled: true
                  cursorShape: prayerCard.isNotifiable ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onEntered: if (prayerCard.isNotifiable && !prayerPanel.editingLocation && !prayerPanel.viewingTomorrow) prayerPanel.cursorIndex = prayerCard.notifyIdx
                  onExited: if (prayerPanel.cursorIndex === prayerCard.notifyIdx) prayerPanel.cursorIndex = -1
                  onClicked: if (prayerPanel.h && prayerCard.isNotifiable) prayerPanel.h.toggleNotify(prayerCard.modelData)
                }

                Column {
                  id: cardInner
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: prayerCard.pad
                  anchors.rightMargin: prayerCard.pad
                  spacing: Style.space(8)

                  // Top row: Name + Bell + Large Time
                  Column {
                    width: parent.width
                    spacing: Style.space(2)

                    RowLayout {
                      width: parent.width
                      spacing: Style.space(8)

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: strings.t("prayer." + prayerCard.modelData)
                        color: prayerPanel.foreground
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.subtitle
                        font.bold: true
                        elide: Text.ElideRight
                      }

                      Item {
                        visible: prayerCard.isNotifiable
                        Layout.preferredWidth: Style.space(20)
                        Layout.preferredHeight: Style.space(20)
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: prayerCard.notifyOn ? "\u{F009A}" : "\u{F009B}"
                          color: prayerCard.notifyOn ? prayerPanel.foreground : prayerPanel.dim
                          opacity: prayerCard.notifyOn ? 0.85 : 0.4
                          font.family: prayerPanel.fontFamily
                          font.pixelSize: Style.font.body
                        }

                        HoverHandler { id: cardBellHover }

                        PanelToolTip {
                          visible: prayerCard.isNotifiable && cardBellHover.hovered
                          text: prayerCard.notifyOn ? strings.t("notify.on") : strings.t("notify.off")
                          fontFamily: prayerPanel.fontFamily
                        }
                      }

                      Text {
                        textFormat: Text.PlainText
                        text: prayerPanel.h ? prayerPanel.h.formatClockString(prayerCard.rawTime) : ""
                        color: prayerCard.isNext ? prayerPanel.accent : prayerPanel.foreground
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.title
                        font.bold: true
                        Layout.alignment: Qt.AlignVCenter
                      }
                    }

                    // Second row: Status subtitle + Relative delta
                    RowLayout {
                      width: parent.width
                      spacing: Style.space(8)

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: {
                          if (prayerPanel.viewingTomorrow) return strings.t("status.tomorrow")
                          if (prayerCard.isNext) return strings.t("status.next")
                          if (!prayerCard.isNotifiable) return strings.t("status.sunrise")
                          return prayerCard.deltaMin > 0 ? strings.t("status.upcoming") : strings.t("status.passed")
                        }
                        color: prayerCard.isNext ? prayerPanel.accent : prayerPanel.dim
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }

                      Text {
                        textFormat: Text.PlainText
                        text: prayerPanel.formatDelta(prayerCard.deltaMin)
                        color: prayerCard.isNext ? prayerPanel.foreground : prayerPanel.dim
                        font.family: prayerPanel.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: prayerCard.isNext
                      }
                    }
                  }

                  // Bottom row: Interactive 24h Daylight & Prayer Timeline Strip
                  Item {
                    id: stripItem
                    width: parent.width
                    height: Style.space(14)

                    readonly property real trackH: Math.max(2, Style.space(3))
                    readonly property real dotSize: Style.space(9)
                    readonly property real usableW: Math.max(1, width - dotSize)
                    function xForFrac(f) {
                      var frac = LayoutMirroring.enabled ? (1 - f) : f
                      return Math.max(0, Math.min(usableW, frac * usableW))
                    }

                    // Base 24h track
                    Rectangle {
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      height: stripItem.trackH
                      radius: height / 2
                      color: Qt.alpha(prayerPanel.foreground, 0.10)

                      // Lit daylight span (Sunrise -> Maghrib)
                      Rectangle {
                        readonly property real x0: Math.min(stripItem.xForFrac(prayerCard.riseFrac), stripItem.xForFrac(prayerCard.setFrac))
                        readonly property real x1: Math.max(stripItem.xForFrac(prayerCard.riseFrac), stripItem.xForFrac(prayerCard.setFrac))
                        x: x0
                        width: Math.max(0, x1 - x0)
                        height: parent.height
                        radius: height / 2
                        color: Qt.alpha(prayerPanel.foreground, 0.28)
                      }
                    }

                    // Current / scrubbed time tick
                    Rectangle {
                      x: stripItem.xForFrac(prayerCard.refFrac) + stripItem.dotSize / 2 - width / 2
                      anchors.verticalCenter: parent.verticalCenter
                      width: 2
                      height: Style.space(8)
                      radius: 1
                      color: prayerPanel.scrubMinutes >= 0
                        ? prayerPanel.accent
                        : Qt.alpha(prayerPanel.foreground, 0.55)
                    }

                    // Prayer position dot (golden for daytime/next, white for night)
                    Rectangle {
                      x: stripItem.xForFrac(prayerCard.prayerFrac)
                      anchors.verticalCenter: parent.verticalCenter
                      width: stripItem.dotSize
                      height: stripItem.dotSize
                      radius: width / 2
                      color: prayerCard.isNext
                        ? prayerPanel.accent
                        : (prayerCard.isDaytimePrayer ? prayerPanel.daylightDot : prayerPanel.foreground)
                      border.width: prayerCard.isNext ? 2 : 0
                      border.color: Qt.alpha(prayerPanel.foreground, 0.9)
                    }

                    // Interactive scrub MouseArea on the timeline strip
                    MouseArea {
                      anchors.fill: parent
                      hoverEnabled: true
                      preventStealing: true
                      cursorShape: Qt.SizeHorCursor
                      onPressed: function(mouse) {
                        var rawFrac = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)))
                        var f = LayoutMirroring.enabled ? (1 - rawFrac) : rawFrac
                        prayerPanel.scrubMinutes = Math.round(f * 1439)
                      }
                      onPositionChanged: function(mouse) {
                        if (!(mouse.buttons & Qt.LeftButton)) return
                        var rawFrac = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)))
                        var f = LayoutMirroring.enabled ? (1 - rawFrac) : rawFrac
                        prayerPanel.scrubMinutes = Math.round(f * 1439)
                      }
                      onReleased: prayerPanel.scrubMinutes = -1
                      onCanceled: prayerPanel.scrubMinutes = -1
                    }
                  }
                }
              }
            }
          }

          // ---- Bottom "+ Change city" Button (World Clock "+ Add a city" style)
          BorderSurface {
            visible: !prayerPanel.showingOptions && !prayerPanel.editingLocation && prayerPanel.h !== null
            width: parent.width
            implicitHeight: addCityRow.implicitHeight + Style.space(16)
            radius: Style.cornerRadius
            color: addCityMouse.containsMouse
              ? Style.hoverFillFor(prayerPanel.foreground, prayerPanel.accent)
              : "transparent"
            borderSpec: Border.controlSpec(addCityMouse.containsMouse ? "hover-cursor" : "normal", prayerPanel.foreground, prayerPanel.accent)

            Row {
              id: addCityRow
              anchors.centerIn: parent
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: "+"
                color: prayerPanel.dim
                font.family: prayerPanel.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                text: (prayerPanel.h && prayerPanel.h.locationLabel !== "")
                  ? strings.t("city.changeWithName").arg(prayerPanel.h.locationLabel)
                  : strings.t("city.add")
                color: prayerPanel.foreground
                font.family: prayerPanel.fontFamily
                font.pixelSize: Style.font.body
              }
            }

            MouseArea {
              id: addCityMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: prayerPanel.startEditingLocation()
            }
          }

          // ---- Inline City & Country Picker + Saved Cities
          Column {
            visible: prayerPanel.editingLocation && !prayerPanel.showingOptions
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

          Text {
            visible: prayerPanel.h !== null && prayerPanel.h.effectiveErrorText !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: prayerPanel.h ? prayerPanel.h.effectiveErrorText : ""
            color: prayerPanel.urgent
            font.family: prayerPanel.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }
}
