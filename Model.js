.pragma library

var MAX_RESPONSE_BYTES = 65536
var DEFAULT_LOCATION = {
  name: "Marrakech",
  country: "Morocco",
  latitude: 31.6295,
  longitude: -7.9811,
  timezone: "Africa/Casablanca"
}
var PRAYER_KEYS = ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"]
var NOTIFY_KEYS = ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"]
var DISPLAY_KEYS = ["Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"]
var BAR_STYLES = ["name-time", "name-countdown", "countdown", "icon"]
var PRE_ALERT_OPTIONS = [0, 5, 10, 15]
var VALID_METHODS = [
  { value: "auto", label: "Auto (by country)" },
  { value: "21", label: "Morocco (Habous)" },
  { value: "4", label: "Umm al-Qura (Makkah)" },
  { value: "3", label: "Muslim World League" },
  { value: "2", label: "ISNA (North America)" },
  { value: "5", label: "Egyptian General Authority" },
  { value: "1", label: "Karachi" },
  { value: "12", label: "UOIF (France)" },
  { value: "13", label: "Diyanet (Turkey)" }
]
var TIMEZONE_RE = /^[A-Za-z_]+(\/[A-Za-z0-9_+\-]+){0,2}$/
var TIME_RE = /^\s*(\d{1,2}):(\d{2})(?:\s.*)?$/
var CONTROL_RE = /[\u0000-\u001F\u007F]/g

function capString(value, maxLen) {
  if (typeof value !== "string") return ""
  var cleaned = value.replace(CONTROL_RE, "").trim()
  if (cleaned.length > maxLen) cleaned = cleaned.slice(0, maxLen)
  return cleaned
}

function neutralizeMarkup(value) {
  var s = typeof value === "string" ? value : (value === null || value === undefined ? "" : String(value))
  return s.replace(CONTROL_RE, "").replace(/</g, "\u2039").replace(/>/g, "\u203A").trim()
}

function pad2(n) {
  return (n < 10 ? "0" : "") + String(n)
}

function parseTime(value) {
  if (typeof value !== "string") return null
  var m = TIME_RE.exec(value)
  if (!m) return null
  var hours = parseInt(m[1], 10)
  var minutes = parseInt(m[2], 10)
  if (isNaN(hours) || isNaN(minutes) || hours < 0 || hours >= 24 || minutes < 0 || minutes >= 60) {
    return null
  }
  return pad2(hours) + ":" + pad2(minutes)
}

function parseGeo(text) {
  if (typeof text !== "string" || text.length === 0 || text.length > MAX_RESPONSE_BYTES) {
    return null
  }
  var parsed
  try {
    parsed = JSON.parse(text)
  } catch (e) {
    return null
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return null
  if (parsed.latitude === null || parsed.latitude === undefined || parsed.latitude === "") return null
  if (parsed.longitude === null || parsed.longitude === undefined || parsed.longitude === "") return null

  var lat = Number(parsed.latitude)
  var lon = Number(parsed.longitude)
  if (!isFinite(lat) || !isFinite(lon)) return null
  if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null

  var name = capString(parsed.name, 64)
  var tzRaw = typeof parsed.timezone === "string" ? parsed.timezone.trim() : ""
  var timezone = TIMEZONE_RE.test(tzRaw) ? tzRaw : ""

  return {
    name: name,
    latitude: lat,
    longitude: lon,
    timezone: timezone
  }
}

function parseTimings(text) {
  if (typeof text !== "string" || text.length === 0 || text.length > MAX_RESPONSE_BYTES) {
    return null
  }
  var parsed
  try {
    parsed = JSON.parse(text)
  } catch (e) {
    return null
  }
  if (!parsed || typeof parsed !== "object" || !parsed.data || typeof parsed.data !== "object") {
    return null
  }
  var rawTimings = parsed.data.timings
  if (!rawTimings || typeof rawTimings !== "object") return null

  var result = {}
  for (var i = 0; i < DISPLAY_KEYS.length; i++) {
    var key = DISPLAY_KEYS[i]
    var t = parseTime(rawTimings[key])
    if (!t) return null
    result[key] = t
  }

  var hijri = null
  var rawHijri = parsed.data.date && parsed.data.date.hijri ? parsed.data.date.hijri : null
  if (rawHijri && typeof rawHijri === "object") {
    var day = capString(rawHijri.day !== undefined && rawHijri.day !== null ? String(rawHijri.day) : "", 32)
    var monthEn = capString(rawHijri.month && typeof rawHijri.month.en === "string" ? rawHijri.month.en : "", 32)
    var monthAr = capString(rawHijri.month && typeof rawHijri.month.ar === "string" ? rawHijri.month.ar : "", 32)
    var year = capString(rawHijri.year !== undefined && rawHijri.year !== null ? String(rawHijri.year) : "", 32)
    if (day && (monthEn || monthAr) && year) {
      hijri = {
        day: day,
        monthEn: monthEn,
        monthAr: monthAr,
        year: year
      }
    }
  }
  var methodName = ""
  var rawMethod = parsed.data.meta && parsed.data.meta.method ? parsed.data.meta.method : null
  if (rawMethod && typeof rawMethod.name === "string") {
    methodName = capString(rawMethod.name, 64)
  }
  result.methodName = methodName
  result.hijri = hijri
  return result
}

function parseGeocodingResults(raw) {
  if (typeof raw !== "string" || raw.length === 0 || raw.length > MAX_RESPONSE_BYTES) {
    return []
  }
  var parsed
  try {
    parsed = JSON.parse(raw)
  } catch (e) {
    return []
  }
  var results = parsed && Array.isArray(parsed.results) ? parsed.results : null
  if (!results || results.length === 0) return []

  var out = []
  for (var i = 0; i < results.length && out.length < 6; i++) {
    var r = results[i]
    if (!r || typeof r !== "object") continue
    var name = capString(typeof r.name === "string" ? r.name : "", 64)
    if (!name) continue
    if (r.latitude === null || r.latitude === undefined || r.latitude === "") continue
    if (r.longitude === null || r.longitude === undefined || r.longitude === "") continue
    var lat = Number(r.latitude)
    var lon = Number(r.longitude)
    if (!isFinite(lat) || !isFinite(lon) || lat < -90 || lat > 90 || lon < -180 || lon > 180) continue

    var admin1 = capString(typeof r.admin1 === "string" ? r.admin1 : "", 40)
    var country = capString(typeof r.country === "string" ? r.country : "", 64)
    var descParts = []
    if (admin1 && admin1 !== name) descParts.push(admin1)
    if (country) descParts.push(country)
    var tzRaw = typeof r.timezone === "string" ? r.timezone.trim() : ""
    var timezone = TIMEZONE_RE.test(tzRaw) ? tzRaw : ""

    out.push({
      name: name,
      country: country,
      description: capString(descParts.join(", "), 80),
      latitude: lat,
      longitude: lon,
      timezone: timezone
    })
  }
  return out
}

function geocodeUrl(query) {
  var q = capString(typeof query === "string" ? query : "", 80)
  return "https://geocoding-api.open-meteo.com/v1/search?name="
    + encodeURIComponent(q)
    + "&count=5&language=en&format=json"
}

function parseUtcOffset(text) {
  if (typeof text !== "string") return null
  var m = /^\s*([+-])(\d{2}):?(\d{2})\s*$/.exec(text)
  if (!m) return null
  var sign = m[1] === "-" ? -1 : 1
  var hours = parseInt(m[2], 10)
  var minutes = parseInt(m[3], 10)
  if (isNaN(hours) || isNaN(minutes) || hours > 14 || minutes >= 60) return null
  var total = sign * (hours * 60 + minutes)
  if (total < -840 || total > 840) return null
  return total
}

function isoDateFromKey(dayKey) {
  var m = /^(\d{2})-(\d{2})-(\d{4})$/.exec(String(dayKey || ""))
  if (!m) return ""
  return m[3] + "-" + m[2] + "-" + m[1]
}

function shiftIsoDate(isoDate, deltaDays) {
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(isoDate || ""))
  if (!m) return ""
  var d = new Date(Date.UTC(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10) + deltaDays))
  return String(d.getUTCFullYear()) + "-" + pad2(d.getUTCMonth() + 1) + "-" + pad2(d.getUTCDate())
}

function buildResolveInput(todayDayKey, today, tomorrow) {
  if (!today || typeof today !== "object") return null
  var todayIso = isoDateFromKey(todayDayKey)
  if (!todayIso) return null
  var prevIso = shiftIsoDate(todayIso, -1)
  var nextIso = shiftIsoDate(todayIso, 1)
  if (!prevIso || !nextIso) return null

  var keys = []
  var lines = []
  for (var i = 0; i < PRAYER_KEYS.length; i++) {
    var k = PRAYER_KEYS[i]
    var t = parseTime(today[k])
    if (!t) return null
    keys.push(k)
    lines.push(todayIso + " " + t)
  }

  var prevIsha = parseTime(today.Isha)
  var nextFajr = parseTime((tomorrow && typeof tomorrow === "object" && tomorrow.Fajr) ? tomorrow.Fajr : today.Fajr)
  if (!prevIsha || !nextFajr) return null

  keys.push("yesterdayIsha")
  lines.push(prevIso + " " + prevIsha)
  keys.push("tomorrowFajr")
  lines.push(nextIso + " " + nextFajr)
  keys.push("nextMidnight")
  lines.push(nextIso + " 00:01")

  return {
    keys: keys,
    payload: lines.join("\n") + "\n"
  }
}

function parseResolvedSchedule(keys, stdoutText) {
  if (!Array.isArray(keys) || typeof stdoutText !== "string") return null
  var rawLines = stdoutText.trim().split(/\r?\n/)
  if (rawLines.length < keys.length) return null

  var out = {}
  for (var i = 0; i < keys.length; i++) {
    var m = /^\s*(-?\d+)\s+([+-]\d{2}:?\d{2})\s*$/.exec(rawLines[i])
    if (!m) return null
    var sec = parseInt(m[1], 10)
    var off = parseUtcOffset(m[2])
    if (!isFinite(sec) || off === null) return null
    out[keys[i]] = {
      ms: sec * 1000,
      offsetMinutes: off
    }
  }
  return out
}

function zoneParts(nowMs, offsetMinutes) {
  var shifted = new Date(Number(nowMs) + Number(offsetMinutes) * 60000)
  return {
    year: shifted.getUTCFullYear(),
    month: shifted.getUTCMonth(),
    day: shifted.getUTCDate(),
    hours: shifted.getUTCHours(),
    minutes: shifted.getUTCMinutes()
  }
}

function hasOffset(offsetMinutes) {
  return typeof offsetMinutes === "number" && isFinite(offsetMinutes)
}

function dateKey(d, offsetMinutes) {
  var date = d instanceof Date ? d : new Date(d)
  if (hasOffset(offsetMinutes)) {
    var p = zoneParts(date.getTime(), offsetMinutes)
    return pad2(p.day) + "-" + pad2(p.month + 1) + "-" + String(p.year)
  }
  return pad2(date.getDate()) + "-" + pad2(date.getMonth() + 1) + "-" + String(date.getFullYear())
}

function toDate(baseDate, hhmm, offsetMinutes) {
  var parsed = parseTime(hhmm)
  if (!parsed) return null
  var parts = parsed.split(":")
  var hours = parseInt(parts[0], 10)
  var minutes = parseInt(parts[1], 10)
  var base = baseDate instanceof Date ? baseDate : new Date(baseDate)
  if (hasOffset(offsetMinutes)) {
    var p = zoneParts(base.getTime(), offsetMinutes)
    return new Date(Date.UTC(p.year, p.month, p.day, hours, minutes, 0, 0) - offsetMinutes * 60000)
  }
  return new Date(
    base.getFullYear(),
    base.getMonth(),
    base.getDate(),
    hours,
    minutes,
    0,
    0
  )
}

function nextPrayer(today, tomorrow, now, offsetMinutes, resolved) {
  if (!today || typeof today !== "object") return null
  var nowDate = now instanceof Date ? now : new Date(now)
  var nowMs = nowDate.getTime()
  if (!isFinite(nowMs)) return null

  for (var i = 0; i < PRAYER_KEYS.length; i++) {
    var key = PRAYER_KEYS[i]
    var entry = resolved && resolved[key] ? resolved[key] : null
    var at = entry ? new Date(entry.ms) : toDate(nowDate, today[key], offsetMinutes)
    if (at && at.getTime() > nowMs) {
      return {
        key: key,
        at: at,
        offsetMinutes: entry ? entry.offsetMinutes : offsetMinutes,
        isTomorrow: false
      }
    }
  }

  var tomorrowEntry = resolved && resolved.tomorrowFajr ? resolved.tomorrowFajr : null
  if (tomorrowEntry) {
    return {
      key: "Fajr",
      at: new Date(tomorrowEntry.ms),
      offsetMinutes: tomorrowEntry.offsetMinutes,
      isTomorrow: true
    }
  }

  var nextDay = hasOffset(offsetMinutes)
    ? new Date(nowMs + 86400000)
    : new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate() + 1)
  var fajrTime = (tomorrow && typeof tomorrow === "object" && tomorrow.Fajr) ? tomorrow.Fajr : today.Fajr
  var nextAt = toDate(nextDay, fajrTime, offsetMinutes)
  if (!nextAt) return null
  return {
    key: "Fajr",
    at: nextAt,
    offsetMinutes: offsetMinutes,
    isTomorrow: true
  }
}

function resolveLocation(settings) {
  var result = {
    name: DEFAULT_LOCATION.name,
    country: DEFAULT_LOCATION.country,
    latitude: DEFAULT_LOCATION.latitude,
    longitude: DEFAULT_LOCATION.longitude,
    timezone: DEFAULT_LOCATION.timezone
  }
  if (!settings || typeof settings !== "object") return result

  if (typeof settings.city === "string") {
    var city = capString(settings.city, 64)
    if (city !== "") {
      result.name = city
      if (typeof settings.country === "string") {
        result.country = capString(settings.country, 64)
      } else if (city !== DEFAULT_LOCATION.name) {
        result.country = ""
      }
    }
  }

  var hasLat = settings.latitude !== null && settings.latitude !== undefined && String(settings.latitude).trim() !== ""
  var hasLon = settings.longitude !== null && settings.longitude !== undefined && String(settings.longitude).trim() !== ""
  if (hasLat && hasLon) {
    var lat = Number(settings.latitude)
    var lon = Number(settings.longitude)
    if (isFinite(lat) && isFinite(lon) && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180) {
      result.latitude = lat
      result.longitude = lon
    }
  }

  if (typeof settings.timezone === "string") {
    var tz = settings.timezone.trim()
    if (TIMEZONE_RE.test(tz)) result.timezone = tz
  }

  return result
}

function resolveMethodId(settings) {
  if (!settings || typeof settings !== "object") return "auto"
  var raw = settings.methodId !== undefined && settings.methodId !== null ? String(settings.methodId).trim() : "auto"
  if (raw === "" || raw === "auto") return "auto"
  var n = parseInt(raw, 10)
  if (!isFinite(n) || n < 0 || n > 99) return "auto"
  return String(n)
}

function resolveAsrSchool(settings) {
  if (!settings || typeof settings !== "object") return 0
  return String(settings.asrSchool) === "1" || settings.asrSchool === 1 ? 1 : 0
}

function resolveHour24(settings) {
  if (!settings || typeof settings !== "object") return true
  if (settings.hour24 === false || settings.hour24 === "false") return false
  return true
}

function resolveBarStyle(settings) {
  if (!settings || typeof settings !== "object") return "name-time"
  var s = String(settings.barStyle || "name-time")
  return BAR_STYLES.indexOf(s) >= 0 ? s : "name-time"
}

function resolvePreAlertMinutes(settings) {
  if (!settings || typeof settings !== "object") return 10
  var n = parseInt(String(settings.preAlertMinutes), 10)
  if (PRE_ALERT_OPTIONS.indexOf(n) >= 0) return n
  return 10
}

function resolvePreAlertNotify(settings) {
  if (!settings || typeof settings !== "object") return false
  return settings.preAlertNotify === true || settings.preAlertNotify === "true"
}

function parseSavedCities(settings) {
  var list = []
  if (settings && Array.isArray(settings.savedCities)) {
    for (var i = 0; i < settings.savedCities.length && list.length < 5; i++) {
      var item = settings.savedCities[i]
      if (!item || typeof item !== "object") continue
      var name = capString(typeof item.name === "string" ? item.name : "", 64)
      var lat = Number(item.latitude)
      var lon = Number(item.longitude)
      if (!name || !isFinite(lat) || !isFinite(lon) || lat < -90 || lat > 90 || lon < -180 || lon > 180) continue
      var tzRaw = typeof item.timezone === "string" ? item.timezone.trim() : ""
      list.push({
        name: name,
        country: capString(typeof item.country === "string" ? item.country : "", 64),
        latitude: lat,
        longitude: lon,
        timezone: TIMEZONE_RE.test(tzRaw) ? tzRaw : ""
      })
    }
  }
  return list
}

function upsertSavedCity(list, loc) {
  if (!loc || typeof loc !== "object" || !loc.name) return Array.isArray(list) ? list : []
  var name = capString(String(loc.name), 64)
  var lat = Number(loc.latitude)
  var lon = Number(loc.longitude)
  if (!name || !isFinite(lat) || !isFinite(lon) || lat < -90 || lat > 90 || lon < -180 || lon > 180) {
    return Array.isArray(list) ? list : []
  }
  var tzRaw = typeof loc.timezone === "string" ? loc.timezone.trim() : ""
  var entry = {
    name: name,
    country: capString(typeof loc.country === "string" ? loc.country : "", 64),
    latitude: lat,
    longitude: lon,
    timezone: TIMEZONE_RE.test(tzRaw) ? tzRaw : ""
  }
  var out = [entry]
  var existing = Array.isArray(list) ? list : []
  for (var i = 0; i < existing.length && out.length < 5; i++) {
    var c = existing[i]
    if (!c || typeof c !== "object") continue
    if (String(c.name).toLowerCase() === name.toLowerCase() && Math.abs(Number(c.latitude) - lat) < 0.05) continue
    out.push(c)
  }
  return out
}

function timingsUrl(dayKey, lat, lon, tz, methodId, school) {
  var url = "https://api.aladhan.com/v1/timings/" + encodeURIComponent(String(dayKey))
    + "?latitude=" + encodeURIComponent(String(lat))
    + "&longitude=" + encodeURIComponent(String(lon))
  if (methodId !== undefined && methodId !== null && String(methodId) !== "" && String(methodId) !== "auto") {
    var mNum = parseInt(String(methodId), 10)
    if (isFinite(mNum) && mNum >= 0) {
      url += "&method=" + String(mNum)
    }
  }
  if (school === 1 || String(school) === "1") {
    url += "&school=1"
  }
  if (tz && typeof tz === "string" && TIMEZONE_RE.test(tz)) {
    url += "&timezonestring=" + encodeURIComponent(tz)
  }
  return url
}

function previousPrayer(today, now, offsetMinutes, resolved) {
  if (!today || typeof today !== "object") return null
  var nowDate = now instanceof Date ? now : new Date(now)
  var nowMs = nowDate.getTime()
  if (!isFinite(nowMs)) return null

  var latest = null
  for (var i = 0; i < PRAYER_KEYS.length; i++) {
    var key = PRAYER_KEYS[i]
    var entry = resolved && resolved[key] ? resolved[key] : null
    var at = entry ? new Date(entry.ms) : toDate(nowDate, today[key], offsetMinutes)
    if (at && at.getTime() <= nowMs) {
      latest = { key: key, at: at }
    }
  }
  if (latest) return latest

  var prevEntry = resolved && resolved.yesterdayIsha ? resolved.yesterdayIsha : null
  if (prevEntry) {
    return { key: "Isha", at: new Date(prevEntry.ms) }
  }

  var prevDay = hasOffset(offsetMinutes)
    ? new Date(nowMs - 86400000)
    : new Date(nowDate.getFullYear(), nowDate.getMonth(), nowDate.getDate() - 1)
  var ishaAt = toDate(prevDay, today.Isha, offsetMinutes)
  return ishaAt ? { key: "Isha", at: ishaAt } : null
}

function previousPrayerAt(today, now, offsetMinutes, resolved) {
  var prev = previousPrayer(today, now, offsetMinutes, resolved)
  return prev ? prev.at : null
}

function previousPrayerKey(today, now, offsetMinutes, resolved) {
  var prev = previousPrayer(today, now, offsetMinutes, resolved)
  return prev ? prev.key : ""
}

function progressFraction(prevAt, nextAt, now) {
  if (!prevAt || !nextAt || !now) return 0
  var prevMs = (prevAt instanceof Date ? prevAt : new Date(prevAt)).getTime()
  var nextMs = (nextAt instanceof Date ? nextAt : new Date(nextAt)).getTime()
  var nowMs = (now instanceof Date ? now : new Date(now)).getTime()
  if (!isFinite(prevMs) || !isFinite(nextMs) || !isFinite(nowMs)) return 0
  var span = nextMs - prevMs
  if (span <= 0) return 0
  var frac = (nowMs - prevMs) / span
  if (frac < 0) return 0
  if (frac > 1) return 1
  return frac
}

function countdownParts(ms) {
  if (typeof ms !== "number" || !isFinite(ms) || ms <= 0) {
    return { hours: 0, minutes: 0 }
  }
  var totalMinutes = Math.ceil(ms / 60000)
  return {
    hours: Math.floor(totalMinutes / 60),
    minutes: totalMinutes % 60
  }
}

function notifyEnabled(settings, key) {
  if (!settings || typeof settings !== "object") return true
  if (!key) return true
  return settings["notify" + String(key)] !== false
}

function minutesOfDay(hhmm) {
  var parsed = parseTime(hhmm)
  if (!parsed) return -1
  var parts = parsed.split(":")
  return parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10)
}

function dayFraction(hhmm) {
  var m = minutesOfDay(hhmm)
  if (m < 0) return 0
  return Math.max(0, Math.min(1, m / 1440))
}

function prayerGlyph(key) {
  if (key === "Fajr" || key === "Sunrise") return "\u{F059C}"
  if (key === "Dhuhr" || key === "Asr") return "\u{F0599}"
  if (key === "Maghrib" || key === "Isha") return "\u{F0594}"
  return "\u{F0599}"
}

function isDaytime(today, now, offsetMinutes) {
  if (!today || typeof today !== "object") return true
  var rise = minutesOfDay(today.Sunrise)
  var set = minutesOfDay(today.Maghrib)
  if (rise < 0 || set < 0) return true
  var nowDate = now instanceof Date ? now : new Date(now)
  var p = hasOffset(offsetMinutes)
    ? zoneParts(nowDate.getTime(), offsetMinutes)
    : { hours: nowDate.getHours(), minutes: nowDate.getMinutes() }
  var curMin = p.hours * 60 + p.minutes
  return curMin >= rise && curMin < set
}

function relativeDeltaMinutes(targetHhmm, refMinutes, isTomorrow) {
  var tMin = minutesOfDay(targetHhmm)
  if (tMin < 0 || typeof refMinutes !== "number" || !isFinite(refMinutes)) return 0
  return tMin + (isTomorrow ? 1440 : 0) - Math.round(refMinutes)
}

function msUntilNextMidnight(now, offsetMinutes, resolved) {
  var base = now instanceof Date ? now : new Date(now)
  if (resolved && resolved.nextMidnight && isFinite(resolved.nextMidnight.ms)) {
    return Math.max(1000, resolved.nextMidnight.ms - base.getTime())
  }
  if (hasOffset(offsetMinutes)) {
    var p = zoneParts(base.getTime(), offsetMinutes)
    var nextMidnightMs = Date.UTC(p.year, p.month, p.day + 1, 0, 1, 0, 0) - offsetMinutes * 60000
    return Math.max(1000, nextMidnightMs - base.getTime())
  }
  var nextMidnightPlusOneMin = new Date(
    base.getFullYear(),
    base.getMonth(),
    base.getDate() + 1,
    0,
    1,
    0,
    0
  )
  return Math.max(1000, nextMidnightPlusOneMin.getTime() - base.getTime())
}
