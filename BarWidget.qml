import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "digordi.prayer-times"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property bool opened: panel.opened
  readonly property bool popoutSwitchClosing: panel.popoutSwitchClosing

  function open() { panel.open() }
  function close() { panel.close() }
  function closeForPopoutSwitch() { panel.closeForPopoutSwitch() }

  property var location: null
  property var today: null
  property var tomorrow: null
  property string todayKey: ""
  property string nextKey: ""
  property var nextAt: null
  property bool nextIsTomorrow: false
  property var now: new Date()
  property int tzOffsetMinutes: -(new Date().getTimezoneOffset())
  property int nextOffsetMinutes: -(new Date().getTimezoneOffset())
  property var resolvedSchedule: null
  property bool soon: false
  property bool loading: false
  property bool fetchFailed: false
  property string errorText: ""
  property int retryCount: 0
  property string lastNotifiedKey: ""
  property string lastPreNotifiedKey: ""
  property bool initialized: false

  readonly property string methodId: Model.resolveMethodId(root.settings)
  readonly property int asrSchool: Model.resolveAsrSchool(root.settings)
  readonly property bool hour24: Model.resolveHour24(root.settings)
  readonly property string barStyle: Model.resolveBarStyle(root.settings)
  readonly property int preAlertMinutes: Model.resolvePreAlertMinutes(root.settings)
  readonly property bool preAlertNotify: Model.resolvePreAlertNotify(root.settings)
  readonly property var savedCities: Model.parseSavedCities(root.settings)
  readonly property string effectiveMethodName: (root.today && root.today.methodName) ? root.today.methodName : strings.t("method")

  readonly property string effectiveErrorText: root.errorText !== "" ? root.errorText : (root.fetchFailed ? strings.t("error") : "")
  readonly property var displayKeys: Model.DISPLAY_KEYS
  readonly property var notifyKeys: Model.NOTIFY_KEYS
  readonly property var retryDelaysMs: [5 * 60 * 1000, 15 * 60 * 1000, 60 * 60 * 1000]
  property int soonWindowMs: root.preAlertMinutes * 60 * 1000

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function formatTime(dateObj) {
    if (!dateObj) return ""
    var p = Model.zoneParts(dateObj.getTime(), root.nextOffsetMinutes)
    var wall = new Date(p.year, p.month, p.day, p.hours, p.minutes, 0, 0)
    return wall.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), root.hour24 ? "HH:mm" : "h:mm AP")
  }

  function formatClockString(hhmm) {
    if (!hhmm) return ""
    var parsed = Model.parseTime(hhmm)
    if (!parsed) return ""
    var parts = parsed.split(":")
    var wall = new Date(2000, 0, 1, parseInt(parts[0], 10), parseInt(parts[1], 10), 0, 0)
    return wall.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), root.hour24 ? "HH:mm" : "h:mm AP")
  }

  function isNotifyEnabled(key) {
    return Model.notifyEnabled(root.settings, key)
  }

  function save(key, value) {
    var entry = Object.assign({}, root.settings || {}, { id: root.moduleName })
    entry[key] = value
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function saveLocation(loc) {
    if (!loc || typeof loc !== "object") return
    var entry = Object.assign({}, root.settings || {}, { id: root.moduleName })
    entry.city = String(loc.name || "")
    entry.country = String(loc.country || "")
    entry.latitude = String(loc.latitude)
    entry.longitude = String(loc.longitude)
    entry.timezone = String(loc.timezone || "")
    var currentList = Model.parseSavedCities(root.settings)
    if (root.location && root.location.name) {
      currentList = Model.upsertSavedCity(currentList, root.location)
    }
    entry.savedCities = Model.upsertSavedCity(currentList, loc)
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
    root.tomorrow = null
    root.refresh()
  }

  function removeSavedCity(name) {
    var currentList = Model.parseSavedCities(root.settings)
    var filtered = currentList.filter(function(c) { return c.name !== name })
    root.save("savedCities", filtered)
  }

  function toggleNotify(key) {
    if (!key || root.notifyKeys.indexOf(key) === -1) return
    root.save("notify" + key, !Model.notifyEnabled(root.settings, key))
  }

  readonly property var prevAt: root.today ? Model.previousPrayerAt(root.today, root.now, root.tzOffsetMinutes, root.resolvedSchedule) : null
  readonly property string prevKey: root.today ? Model.previousPrayerKey(root.today, root.now, root.tzOffsetMinutes, root.resolvedSchedule) : ""
  readonly property real progress: Model.progressFraction(root.prevAt, root.nextAt, root.now)

  readonly property string countdownText: {
    if (!root.nextAt) return ""
    var diff = root.nextAt.getTime() - root.now.getTime()
    var parts = Model.countdownParts(diff)
    if (parts.hours > 0) {
      return strings.t("countdown.hm")
        .arg(Commons.I18n.formatNumber(parts.hours))
        .arg(Commons.I18n.formatNumber(parts.minutes))
    }
    if (parts.minutes > 0) {
      return strings.t("countdown.m").arg(Commons.I18n.formatNumber(parts.minutes))
    }
    return strings.t("countdown.now")
  }

  readonly property string barTimeText: {
    if (root.nextAt) return root.formatTime(root.nextAt)
    if (root.nextKey !== "" && root.today && root.today[root.nextKey]) {
      return root.formatClockString(root.today[root.nextKey])
    }
    return ""
  }

  readonly property bool isDayNow: root.today ? Model.isDaytime(root.today, root.now, root.tzOffsetMinutes) : true
  property int peekIndex: -1

  function cycleBarStyle() {
    var idx = Model.BAR_STYLES.indexOf(root.barStyle)
    var next = Model.BAR_STYLES[(idx + 1) % Model.BAR_STYLES.length]
    root.save("barStyle", next)
  }

  function stepPeek(delta) {
    if (!root.today) return
    var keys = Model.DISPLAY_KEYS
    if (root.peekIndex < 0) {
      var cur = keys.indexOf(root.nextKey)
      root.peekIndex = cur >= 0 ? cur : 0
    }
    var step = delta > 0 ? -1 : 1
    root.peekIndex = (root.peekIndex + step + keys.length) % keys.length
    peekResetTimer.restart()
  }

  readonly property string barLabel: {
    var activeKey = (root.peekIndex >= 0 && root.today) ? Model.DISPLAY_KEYS[root.peekIndex] : root.nextKey
    var glyph = activeKey !== "" ? Model.prayerGlyph(activeKey) : (root.isDayNow ? "\u{F0599}" : "\u{F0594}")
    if (root.peekIndex >= 0 && root.today) {
      var pk = Model.DISPLAY_KEYS[root.peekIndex]
      var pt = root.formatClockString(root.today[pk] || "")
      if (root.vertical) return glyph
      return pt !== "" ? glyph + "  " + strings.t("prayer." + pk) + " " + pt : glyph + "  " + strings.t("prayer." + pk)
    }
    if (root.vertical || root.nextKey === "" || root.barStyle === "icon") return glyph
    var prayerName = strings.t("prayer." + root.nextKey)
    if (root.barStyle === "countdown") {
      return root.countdownText !== "" ? glyph + "  " + root.countdownText : glyph
    }
    if (root.barStyle === "name-countdown") {
      return root.countdownText !== "" ? glyph + "  " + prayerName + " · " + root.countdownText : glyph + "  " + prayerName
    }
    if (root.barTimeText !== "") return glyph + "  " + prayerName + " " + root.barTimeText
    return glyph + "  " + prayerName
  }

  readonly property string locationLabel: {
    if (!root.location || !root.location.name) return ""
    if (root.location.country && root.location.country !== root.location.name) {
      return root.location.name + ", " + root.location.country
    }
    return root.location.name
  }

  readonly property string tooltipLabel: {
    if (root.nextKey !== "" && root.barTimeText !== "" && root.countdownText !== "") {
      var prayerName = Model.neutralizeMarkup(strings.t("prayer." + root.nextKey))
      var timeStr = Model.neutralizeMarkup(root.barTimeText)
      var countdownStr = Model.neutralizeMarkup(root.countdownText)
      var base = strings.t("tooltip.next").arg(prayerName).arg(timeStr).arg(countdownStr)
      if (root.location && root.location.name) {
        return base + " · " + Model.neutralizeMarkup(root.location.name)
      }
      return base
    }
    if (root.location && root.location.name) {
      var method = (root.today && root.today.methodName) ? root.today.methodName : strings.t("method")
      return Model.neutralizeMarkup(root.location.name) + " · " + Model.neutralizeMarkup(method)
    }
    return strings.t("tooltip.loading")
  }

  readonly property string hijriLine: {
    if (!root.today || !root.today.hijri) return ""
    var h = root.today.hijri
    var month = Commons.I18n.rightToLeft ? (h.monthAr || h.monthEn) : (h.monthEn || h.monthAr)
    if (!month) return ""
    return strings.t("hijri").arg(h.day).arg(month).arg(h.year)
  }

  readonly property string metaLine: {
    var loc = (root.location && root.location.name) ? root.location.name : ""
    var hijri = root.hijriLine
    if (loc && hijri) return strings.t("meta").arg(loc).arg(hijri)
    return loc || hijri
  }

  function scheduleMidnight() {
    midnightTimer.stop()
    midnightTimer.interval = Model.msUntilNextMidnight(new Date(), root.tzOffsetMinutes, root.resolvedSchedule)
    midnightTimer.start()
  }

  function scheduleRetry() {
    retryTimer.stop()
    var idx = Math.min(root.retryCount, root.retryDelaysMs.length - 1)
    retryTimer.interval = root.retryDelaysMs[idx]
    root.retryCount = root.retryCount + 1
    retryTimer.start()
  }

  function handleFetchFailure() {
    root.loading = false
    root.fetchFailed = true
    root.scheduleRetry()
  }

  function refresh() {
    if (tzProc.running || todayProc.running) return
    retryTimer.stop()
    root.location = Model.resolveLocation(root.settings || {})
    root.resolvedSchedule = null
    root.loading = true
    if (root.location.timezone !== "") {
      tzProc.command = ["env", "TZ=" + root.location.timezone, "date", "+%z"]
      tzProc.running = true
    } else {
      root.tzOffsetMinutes = -(new Date().getTimezoneOffset())
      root.scheduleMidnight()
      root.startTodayFetch()
    }
  }

  function startResolveSchedule() {
    if (!root.today || root.todayKey === "") return
    var req = Model.buildResolveInput(root.todayKey, root.today, root.tomorrow)
    if (!req) return
    if (resolveTimesProc.running) resolveTimesProc.running = false
    resolveTimesProc.pendingKeys = req.keys
    resolveTimesProc.pendingPayload = req.payload
    var tz = root.location && root.location.timezone ? root.location.timezone : ""
    resolveTimesProc.command = tz !== ""
      ? ["env", "TZ=" + tz, "date", "-f", "-", "+%s %z"]
      : ["date", "-f", "-", "+%s %z"]
    resolveTimesProc.stdinEnabled = true
    resolveTimesProc.running = true
  }

  function startTodayFetch() {
    if (!root.location) {
      root.handleFetchFailure()
      return
    }
    var nowDate = new Date()
    var key = Model.dateKey(nowDate, root.tzOffsetMinutes)
    var url = Model.timingsUrl(key, root.location.latitude, root.location.longitude, root.location.timezone, root.methodId, root.asrSchool)
    todayProc.pendingDayKey = key
    todayProc.pendingFetchSignature = root.location.latitude + "," + root.location.longitude + "," + root.location.timezone + "," + root.methodId + "," + root.asrSchool
    todayProc.command = ["curl", "-fsS", "--max-time", "8", "--max-filesize", "65536", url]
    todayProc.running = true
  }

  function startTomorrowFetch() {
    if (!root.location || tomorrowProc.running) return
    var nowDate = new Date()
    var nextDay = new Date(nowDate.getTime() + 86400000)
    var key = Model.dateKey(nextDay, root.tzOffsetMinutes)
    var url = Model.timingsUrl(key, root.location.latitude, root.location.longitude, root.location.timezone, root.methodId, root.asrSchool)
    tomorrowProc.command = ["curl", "-fsS", "--max-time", "8", "--max-filesize", "65536", url]
    tomorrowProc.running = true
  }

  function armEventTimer(nowDate) {
    eventTimer.stop()
    if (!root.nextAt) return
    var diff = root.nextAt.getTime() - nowDate.getTime()
    if (diff <= 0) diff = 1000
    var maxInterval = 6 * 60 * 60 * 1000
    eventTimer.interval = Math.max(1000, Math.min(diff, maxInterval))
    eventTimer.start()
  }

  function armSoonTimer(nowDate) {
    soonTimer.stop()
    if (!root.nextAt || root.soonWindowMs <= 0) {
      root.soon = false
      return
    }
    var remaining = root.nextAt.getTime() - nowDate.getTime()
    if (remaining <= root.soonWindowMs) {
      root.soon = true
      return
    }
    root.soon = false
    var waitMs = remaining - root.soonWindowMs
    var maxInterval = 6 * 60 * 60 * 1000
    soonTimer.interval = Math.max(1000, Math.min(waitMs, maxInterval))
    soonTimer.start()
  }

  function recompute() {
    var nowDate = new Date()
    root.now = nowDate
    var currentDayKey = Model.dateKey(nowDate, root.tzOffsetMinutes)
    if (root.todayKey !== "" && root.todayKey !== currentDayKey) {
      root.scheduleMidnight()
      root.refresh()
      return
    }
    if (!root.today) {
      root.nextKey = ""
      root.nextAt = null
      root.nextIsTomorrow = false
      root.soon = false
      eventTimer.stop()
      soonTimer.stop()
      return
    }
    var next = Model.nextPrayer(root.today, root.tomorrow, nowDate, root.tzOffsetMinutes, root.resolvedSchedule)
    if (!next) {
      root.nextKey = ""
      root.nextAt = null
      root.nextOffsetMinutes = root.tzOffsetMinutes
      root.nextIsTomorrow = false
      root.soon = false
      eventTimer.stop()
      soonTimer.stop()
      return
    }
    root.nextKey = next.key
    root.nextAt = next.at
    root.nextOffsetMinutes = typeof next.offsetMinutes === "number" ? next.offsetMinutes : root.tzOffsetMinutes
    root.nextIsTomorrow = !!next.isTomorrow
    root.armEventTimer(nowDate)
    root.armSoonTimer(nowDate)
  }

  function sendNotification(prayerKey) {
    if (!prayerKey) return
    var title = Model.neutralizeMarkup(strings.t("notify.title"))
    var prayerLabel = Model.neutralizeMarkup(strings.t("prayer." + prayerKey))
    var body = Model.neutralizeMarkup(strings.t("notify.body").arg(prayerLabel))
    notifyProc.running = false
    notifyProc.command = ["omarchy-notification-send", title, body]
    notifyProc.running = true
  }

  function sendPreNotification(prayerKey, mins) {
    if (!prayerKey || mins <= 0) return
    var title = Model.neutralizeMarkup(strings.t("notify.pre.title"))
    var prayerLabel = Model.neutralizeMarkup(strings.t("prayer." + prayerKey))
    var body = Model.neutralizeMarkup(strings.t("notify.pre.body").arg(prayerLabel).arg(Commons.I18n.formatNumber(mins)))
    notifyProc.running = false
    notifyProc.command = ["omarchy-notification-send", title, body]
    notifyProc.running = true
  }

  onSettingsChanged: {
    if (!root.initialized) return
    var resolved = Model.resolveLocation(root.settings || {})
    var newSig = resolved.latitude + "," + resolved.longitude + "," + resolved.timezone + "," + root.methodId + "," + root.asrSchool
    if (!root.location || (todayProc.pendingFetchSignature !== "" && newSig !== todayProc.pendingFetchSignature)) {
      root.tomorrow = null
      root.refresh()
    } else {
      if (resolved.name !== root.location.name || resolved.country !== root.location.country) {
        root.location = resolved
      }
      root.recompute()
    }
  }

  Component.onCompleted: {
    initialized = true
    scheduleMidnight()
    refresh()
  }

  Process {
    id: tzProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsedOffset = Model.parseUtcOffset(text)
        root.tzOffsetMinutes = parsedOffset !== null ? parsedOffset : -(new Date().getTimezoneOffset())
        root.scheduleMidnight()
        root.startTodayFetch()
      }
    }
  }

  Process {
    id: todayProc
    property string pendingDayKey: ""
    property string pendingFetchSignature: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseTimings(text)
        if (!parsed) {
          root.handleFetchFailure()
          return
        }
        root.today = parsed
        root.todayKey = todayProc.pendingDayKey
        root.resolvedSchedule = null
        root.loading = false
        root.fetchFailed = false
        root.errorText = ""
        root.retryCount = 0
        root.recompute()
        root.startResolveSchedule()
        root.startTomorrowFetch()
      }
    }
  }

  Process {
    id: tomorrowProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseTimings(text)
        if (!parsed) return
        root.tomorrow = parsed
        root.recompute()
        root.startResolveSchedule()
      }
    }
  }

  Process {
    id: resolveTimesProc
    property var pendingKeys: []
    property string pendingPayload: ""
    onStarted: {
      if (stdinEnabled) {
        write(pendingPayload)
        pendingPayload = ""
        stdinEnabled = false
      }
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseResolvedSchedule(resolveTimesProc.pendingKeys, text)
        if (!parsed) return
        root.resolvedSchedule = parsed
        root.scheduleMidnight()
        root.recompute()
      }
    }
  }

  Process {
    id: notifyProc
  }

  Timer {
    id: ticker
    interval: 15000
    repeat: true
    triggeredOnStart: true
    running: root.opened || button.tooltipHovered || root.barStyle === "countdown" || root.barStyle === "name-countdown"
    onTriggered: root.now = new Date()
  }

  Timer {
    id: soonTimer
    repeat: false
    onTriggered: {
      var nowDate = new Date()
      root.now = nowDate
      if (root.nextAt && root.soonWindowMs > 0 && (root.nextAt.getTime() - nowDate.getTime()) <= root.soonWindowMs) {
        root.soon = true
        if (root.preAlertNotify && root.nextKey !== "" && Model.notifyEnabled(root.settings, root.nextKey)) {
          var preId = Model.dateKey(root.nextAt, root.tzOffsetMinutes) + ":" + root.nextKey + ":pre"
          if (root.lastPreNotifiedKey !== preId) {
            root.lastPreNotifiedKey = preId
            root.sendPreNotification(root.nextKey, root.preAlertMinutes)
          }
        }
      } else {
        root.armSoonTimer(nowDate)
      }
    }
  }

  Timer {
    id: eventTimer
    repeat: false
    onTriggered: {
      var nowDate = new Date()
      root.now = nowDate
      if (root.nextAt && root.nextKey !== "") {
        var delta = nowDate.getTime() - root.nextAt.getTime()
        if (delta >= -2000 && delta <= 2 * 60 * 1000) {
          var notifyId = Model.dateKey(root.nextAt, root.tzOffsetMinutes) + ":" + root.nextKey
          if (root.lastNotifiedKey !== notifyId) {
            root.lastNotifiedKey = notifyId
            if (Model.notifyEnabled(root.settings, root.nextKey)) {
              root.sendNotification(root.nextKey)
            }
          }
        }
      }
      root.recompute()
    }
  }

  Timer {
    id: midnightTimer
    repeat: false
    onTriggered: {
      root.scheduleMidnight()
      root.refresh()
    }
  }

  Timer {
    id: retryTimer
    repeat: false
    onTriggered: root.refresh()
  }

  Timer {
    id: peekResetTimer
    interval: 4000
    repeat: false
    onTriggered: root.peekIndex = -1
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    tooltipText: root.tooltipLabel
    active: root.soon
    activeColor: Commons.Color.accent
    onPressed: function(mouseButton) {
      root.peekIndex = -1
      peekResetTimer.stop()
      if (mouseButton === Qt.RightButton) {
        root.refresh()
      } else if (mouseButton === Qt.MiddleButton) {
        root.cycleBarStyle()
      } else if (mouseButton === Qt.LeftButton) {
        panel.toggle()
      }
    }
    onWheelMoved: function(delta) {
      root.stepPeek(delta)
    }
  }

  PrayerPanel {
    id: panel
    bar: root.bar
    hostWidget: root
    anchorItem: button
  }
}
