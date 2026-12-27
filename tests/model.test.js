"use strict"

const assert = require("assert")
const fs = require("fs")
const path = require("path")

function loadModel() {
  const filePath = path.join(__dirname, "..", "Model.js")
  const raw = fs.readFileSync(filePath, "utf8")
  const source = raw.replace(/^\s*\.pragma\s+library\s*\n/, "")
  const fn = new Function(
    source +
      "\nreturn { NOTIFY_KEYS, parseGeo, parseTimings, parseTime, parseUtcOffset, zoneParts, buildResolveInput, parseResolvedSchedule, parseGeocodingResults, geocodeUrl, dateKey, toDate, nextPrayer, previousPrayer, previousPrayerAt, previousPrayerKey, progressFraction, countdownParts, notifyEnabled, resolveLocation, resolveMethodId, resolveAsrSchool, resolveHour24, resolveBarStyle, resolvePreAlertMinutes, resolvePreAlertNotify, parseSavedCities, upsertSavedCity, minutesOfDay, dayFraction, prayerGlyph, isDaytime, relativeDeltaMinutes, timingsUrl, neutralizeMarkup, msUntilNextMidnight };"
  )
  return fn()
}

const Model = loadModel()

// 1. Time parsing, including timezone suffixes like "05:35 (+01)"
assert.strictEqual(Model.parseTime("05:35"), "05:35")
assert.strictEqual(Model.parseTime("5:07"), "05:07")
assert.strictEqual(Model.parseTime("05:35 (+01)"), "05:35")
assert.strictEqual(Model.parseTime("19:17 (WEST)"), "19:17")
assert.strictEqual(Model.parseTime("24:00"), null)
assert.strictEqual(Model.parseTime("12:60"), null)
assert.strictEqual(Model.parseTime("not-a-time"), null)

// 2. parseTimings with timezone suffix and hijri metadata
const sampleTimingsJson = JSON.stringify({
  code: 200,
  status: "OK",
  data: {
    timings: {
      Fajr: "05:35 (+01)",
      Sunrise: "06:57 (+01)",
      Dhuhr: "12:22 (+01)",
      Asr: "15:26 (+01)",
      Maghrib: "17:47 (+01)",
      Isha: "19:17 (+01)"
    },
    date: {
      hijri: {
        day: "18",
        month: { en: "Rajab", ar: "رَجَب" },
        year: "1448"
      }
    }
  }
})

const parsedToday = Model.parseTimings(sampleTimingsJson)
assert.ok(parsedToday)
assert.strictEqual(parsedToday.Fajr, "05:35")
assert.strictEqual(parsedToday.Sunrise, "06:57")
assert.strictEqual(parsedToday.Dhuhr, "12:22")
assert.strictEqual(parsedToday.Asr, "15:26")
assert.strictEqual(parsedToday.Maghrib, "17:47")
assert.strictEqual(parsedToday.Isha, "19:17")
assert.deepStrictEqual(parsedToday.hijri, {
  day: "18",
  monthEn: "Rajab",
  monthAr: "رَجَب",
  year: "1448"
})

const parsedTomorrow = {
  Fajr: "05:36",
  Sunrise: "06:58",
  Dhuhr: "12:23",
  Asr: "15:27",
  Maghrib: "17:48",
  Isha: "19:18",
  hijri: null
}

// 3. nextPrayer before Fajr, mid-day (skips Sunrise), and after Isha (returns tomorrow's Fajr)
const beforeFajr = Model.nextPrayer(parsedToday, parsedTomorrow, new Date(2026, 11, 27, 4, 0, 0))
assert.strictEqual(beforeFajr.key, "Fajr")
assert.strictEqual(beforeFajr.isTomorrow, false)
assert.strictEqual(beforeFajr.at.getHours(), 5)
assert.strictEqual(beforeFajr.at.getMinutes(), 35)

// Between Fajr and Sunrise: must skip Sunrise and return Dhuhr
const afterFajrBeforeSunrise = Model.nextPrayer(parsedToday, parsedTomorrow, new Date(2026, 11, 27, 6, 0, 0))
assert.strictEqual(afterFajrBeforeSunrise.key, "Dhuhr")
assert.strictEqual(afterFajrBeforeSunrise.isTomorrow, false)

// Mid-day: between Dhuhr and Asr -> Asr
const midDay = Model.nextPrayer(parsedToday, parsedTomorrow, new Date(2026, 11, 27, 13, 38, 0))
assert.strictEqual(midDay.key, "Asr")
assert.strictEqual(midDay.isTomorrow, false)
assert.strictEqual(midDay.at.getHours(), 15)
assert.strictEqual(midDay.at.getMinutes(), 26)

// After Isha: returns tomorrow's Fajr
const afterIsha = Model.nextPrayer(parsedToday, parsedTomorrow, new Date(2026, 11, 27, 21, 0, 0))
assert.strictEqual(afterIsha.key, "Fajr")
assert.strictEqual(afterIsha.isTomorrow, true)
assert.strictEqual(afterIsha.at.getDate(), 28)
assert.strictEqual(afterIsha.at.getHours(), 5)
assert.strictEqual(afterIsha.at.getMinutes(), 36)

// After Isha without tomorrow data: falls back to today's Fajr + 1 day
const afterIshaFallback = Model.nextPrayer(parsedToday, null, new Date(2026, 11, 27, 21, 0, 0))
assert.strictEqual(afterIshaFallback.key, "Fajr")
assert.strictEqual(afterIshaFallback.isTomorrow, true)
assert.strictEqual(afterIshaFallback.at.getDate(), 28)
assert.strictEqual(afterIshaFallback.at.getHours(), 5)
assert.strictEqual(afterIshaFallback.at.getMinutes(), 35)

// 4. Markup-shaped input in geo name and hijri fields
const markupGeo = Model.parseGeo(
  JSON.stringify({
    name: '<img src="https://example.invalid/tracker">Casablanca',
    latitude: 33.58831,
    longitude: -7.61138,
    timezone: "Africa/Casablanca"
  })
)
assert.ok(markupGeo)
assert.strictEqual(typeof markupGeo.name, "string")
assert.ok(markupGeo.name.length <= 64)
const safeTooltipArg = Model.neutralizeMarkup(markupGeo.name)
assert.ok(!safeTooltipArg.includes("<"))
assert.ok(!safeTooltipArg.includes(">"))

const markupTimings = Model.parseTimings(
  JSON.stringify({
    data: {
      timings: {
        Fajr: "05:35",
        Sunrise: "06:57",
        Dhuhr: "12:22",
        Asr: "15:26",
        Maghrib: "17:47",
        Isha: "19:17"
      },
      date: {
        hijri: {
          day: "<b>18</b>",
          month: { en: "<img src=x>Rajab", ar: "<script>رجب</script>" },
          year: "1448"
        }
      }
    }
  })
)
assert.ok(markupTimings)
assert.strictEqual(typeof markupTimings.hijri.monthEn, "string")
assert.ok(markupTimings.hijri.monthEn.length <= 32)
assert.ok(markupTimings.hijri.monthAr.length <= 32)

// 5. Out-of-range latitude/longitude and bad timezone
assert.strictEqual(
  Model.parseGeo(JSON.stringify({ name: "BadLat", latitude: 95, longitude: 0, timezone: "UTC" })),
  null
)
assert.strictEqual(
  Model.parseGeo(JSON.stringify({ name: "BadLon", latitude: 0, longitude: -181, timezone: "UTC" })),
  null
)
assert.strictEqual(
  Model.parseGeo(JSON.stringify({ name: "EmptyLat", latitude: "", longitude: 0 })),
  null
)
const badTzGeo = Model.parseGeo(
  JSON.stringify({ name: "City", latitude: 21.42, longitude: 39.82, timezone: "Asia/Riyadh;rm -rf /" })
)
assert.ok(badTzGeo)
assert.strictEqual(badTzGeo.timezone, "")

// 6. Invalid JSON and oversized response
assert.strictEqual(Model.parseGeo("{not json"), null)
assert.strictEqual(Model.parseTimings("{not json"), null)
assert.strictEqual(Model.parseTimings(""), null)
assert.strictEqual(Model.parseTimings("x".repeat(70000)), null)

// 7. dateKey, timingsUrl encoding (auto method by default), and resolveLocation
assert.strictEqual(Model.dateKey(new Date(2026, 0, 5)), "05-01-2026")
assert.strictEqual(
  Model.timingsUrl("27-12-2026", 31.6295, -7.9811, "Africa/Casablanca"),
  "https://api.aladhan.com/v1/timings/27-12-2026?latitude=31.6295&longitude=-7.9811&timezonestring=Africa%2FCasablanca"
)
assert.strictEqual(
  Model.timingsUrl("27-12-2026", 31.6295, -7.9811, "Africa/Casablanca", 21),
  "https://api.aladhan.com/v1/timings/27-12-2026?latitude=31.6295&longitude=-7.9811&method=21&timezonestring=Africa%2FCasablanca"
)

const defaultLoc = Model.resolveLocation({})
assert.deepStrictEqual(defaultLoc, {
  name: "Marrakech",
  country: "Morocco",
  latitude: 31.6295,
  longitude: -7.9811,
  timezone: "Africa/Casablanca"
})

const customLoc = Model.resolveLocation({
  city: "Rabat",
  country: "Morocco",
  latitude: "34.0209",
  longitude: -6.8416,
  timezone: "Africa/Casablanca"
})
assert.deepStrictEqual(customLoc, {
  name: "Rabat",
  country: "Morocco",
  latitude: 34.0209,
  longitude: -6.8416,
  timezone: "Africa/Casablanca"
})

const invalidLatLoc = Model.resolveLocation({
  city: "BadCoords",
  latitude: 95,
  longitude: -7.6,
  timezone: "Invalid;Zone"
})
assert.strictEqual(invalidLatLoc.name, "BadCoords")
assert.strictEqual(invalidLatLoc.latitude, 31.6295)
assert.strictEqual(invalidLatLoc.longitude, -7.9811)
assert.strictEqual(invalidLatLoc.timezone, "Africa/Casablanca")

// 8. previousPrayerAt and previousPrayerKey
const prevMidDay = Model.previousPrayerAt(parsedToday, new Date(2026, 11, 27, 13, 38, 0))
assert.ok(prevMidDay)
assert.strictEqual(prevMidDay.getDate(), 27)
assert.strictEqual(prevMidDay.getHours(), 12)
assert.strictEqual(prevMidDay.getMinutes(), 22)
assert.strictEqual(Model.previousPrayerKey(parsedToday, new Date(2026, 11, 27, 13, 38, 0)), "Dhuhr")

const prevBeforeFajr = Model.previousPrayerAt(parsedToday, new Date(2026, 11, 27, 3, 15, 0))
assert.ok(prevBeforeFajr)
assert.strictEqual(prevBeforeFajr.getDate(), 26)
assert.strictEqual(prevBeforeFajr.getHours(), 19)
assert.strictEqual(prevBeforeFajr.getMinutes(), 17)
assert.strictEqual(Model.previousPrayerKey(parsedToday, new Date(2026, 11, 27, 3, 15, 0)), "Isha")

// 9. progressFraction: mid-way and clamping
const pStart = new Date(2026, 11, 27, 12, 0, 0)
const pEnd = new Date(2026, 11, 27, 16, 0, 0)
const pMid = new Date(2026, 11, 27, 14, 0, 0)
assert.ok(Math.abs(Model.progressFraction(pStart, pEnd, pMid) - 0.5) < 1e-6)
assert.strictEqual(Model.progressFraction(pStart, pEnd, new Date(2026, 11, 27, 11, 0, 0)), 0)
assert.strictEqual(Model.progressFraction(pStart, pEnd, new Date(2026, 11, 27, 17, 0, 0)), 1)
assert.strictEqual(Model.progressFraction(null, pEnd, pMid), 0)
assert.strictEqual(Model.progressFraction(pEnd, pStart, pMid), 0)

// 10. countdownParts
assert.deepStrictEqual(Model.countdownParts(59000), { hours: 0, minutes: 1 })
assert.deepStrictEqual(Model.countdownParts(3725000), { hours: 1, minutes: 3 })
assert.deepStrictEqual(Model.countdownParts(-1000), { hours: 0, minutes: 0 })
assert.deepStrictEqual(Model.countdownParts(0), { hours: 0, minutes: 0 })

// 11. notifyEnabled
assert.strictEqual(Model.notifyEnabled(null, "Asr"), true)
assert.strictEqual(Model.notifyEnabled({}, "Asr"), true)
assert.strictEqual(Model.notifyEnabled({ notifyAsr: true }, "Asr"), true)
assert.strictEqual(Model.notifyEnabled({ notifyAsr: false }, "Asr"), false)
assert.strictEqual(Model.notifyEnabled({ notifyAsr: false }, "Fajr"), true)

// 12. parseGeocodingResults and geocodeUrl
assert.strictEqual(
  Model.geocodeUrl("Paris France"),
  "https://geocoding-api.open-meteo.com/v1/search?name=Paris%20France&count=5&language=en&format=json"
)
const geoSuggestions = Model.parseGeocodingResults(
  JSON.stringify({
    results: [
      {
        name: "Paris",
        admin1: "Île-de-France",
        country: "France",
        latitude: 48.85341,
        longitude: 2.3488,
        timezone: "Europe/Paris"
      },
      {
        name: "Invalid",
        latitude: 120,
        longitude: 2.0,
        timezone: "Europe/Paris"
      }
    ]
  })
)
assert.strictEqual(geoSuggestions.length, 1)
assert.deepStrictEqual(geoSuggestions[0], {
  name: "Paris",
  country: "France",
  description: "Île-de-France, France",
  latitude: 48.85341,
  longitude: 2.3488,
  timezone: "Europe/Paris"
})
assert.deepStrictEqual(Model.parseGeocodingResults("{bad"), [])

// 13. Cross-timezone dateKey, toDate, nextPrayer, previousPrayer, msUntilNextMidnight
assert.strictEqual(Model.parseUtcOffset("+0900\n"), 540)
assert.strictEqual(Model.parseUtcOffset("-0500"), -300)
assert.strictEqual(Model.parseUtcOffset("+05:30"), 330)
assert.strictEqual(Model.parseUtcOffset("bad"), null)

// At 2026-12-27 20:00 UTC:
// - In Tokyo (UTC+9, +540 min), it is already 2026-12-28 05:00!
// - In New York (UTC-5, -300 min), it is 2026-12-27 15:00!
const utcInstant = new Date(Date.UTC(2026, 11, 27, 20, 0, 0))
assert.strictEqual(Model.dateKey(utcInstant, 540), "28-12-2026")
assert.strictEqual(Model.dateKey(utcInstant, -300), "27-12-2026")

// Tokyo at 05:00 JST on Dec 28 -> next prayer is Fajr at 05:35 JST (= Dec 27 20:35 UTC)
const tokyoNext = Model.nextPrayer(parsedToday, parsedTomorrow, utcInstant, 540)
assert.strictEqual(tokyoNext.key, "Fajr")
assert.strictEqual(tokyoNext.isTomorrow, false)
assert.strictEqual(tokyoNext.at.toISOString(), "2026-12-27T20:35:00.000Z")

// New York at 15:00 EST on Dec 27 -> next prayer is Asr at 15:26 EST (= Dec 27 20:26 UTC)
const nyNext = Model.nextPrayer(parsedToday, parsedTomorrow, utcInstant, -300)
assert.strictEqual(nyNext.key, "Asr")
assert.strictEqual(nyNext.isTomorrow, false)
assert.strictEqual(nyNext.at.toISOString(), "2026-12-27T20:26:00.000Z")

// New York previous prayer at 15:00 EST -> Dhuhr at 12:22 EST (= Dec 27 17:22 UTC)
const nyPrev = Model.previousPrayerAt(parsedToday, utcInstant, -300)
assert.strictEqual(nyPrev.toISOString(), "2026-12-27T17:22:00.000Z")

// Tokyo next midnight + 1 min from 2026-12-27 20:00 UTC (05:00 JST Dec 28) -> 2026-12-29 00:01 JST = 19h 1m away
const tokyoMidnightMs = Model.msUntilNextMidnight(utcInstant, 540)
assert.strictEqual(tokyoMidnightMs, (19 * 60 + 1) * 60 * 1000)

// 14. Per-prayer resolved timestamps across a DST transition
// Suppose refresh ran at 00:30 EDT (-0400), but clocks fall back at 02:00 to EST (-0500).
// Even though offsetAtRefresh is -240, Fajr (05:35) and later prayers have -0500 (-300).
const dstReq = Model.buildResolveInput("01-11-2026", parsedToday, parsedTomorrow)
assert.ok(dstReq)
assert.strictEqual(dstReq.keys.length, 8)
assert.ok(dstReq.payload.includes("2026-11-01 05:35\n"))
assert.ok(dstReq.payload.includes("2026-10-31 19:17\n"))
assert.ok(dstReq.payload.includes("2026-11-02 05:36\n"))
assert.ok(dstReq.payload.includes("2026-11-02 00:01\n"))

// Simulated `date -f - "+%s %z"` output where yesterdayIsha is -0400 and today's prayers are -0500
const fajrUtcSec = Math.floor(Date.UTC(2026, 10, 1, 10, 35, 0) / 1000) // 05:35 EST (-0500) = 10:35 UTC
const dhuhrUtcSec = Math.floor(Date.UTC(2026, 10, 1, 17, 22, 0) / 1000)
const asrUtcSec = Math.floor(Date.UTC(2026, 10, 1, 20, 26, 0) / 1000)
const maghribUtcSec = Math.floor(Date.UTC(2026, 10, 1, 22, 47, 0) / 1000)
const ishaUtcSec = Math.floor(Date.UTC(2026, 10, 2, 0, 17, 0) / 1000)
const yIshaUtcSec = Math.floor(Date.UTC(2026, 9, 31, 23, 17, 0) / 1000) // 19:17 EDT (-0400) = 23:17 UTC
const tFajrUtcSec = Math.floor(Date.UTC(2026, 10, 2, 10, 36, 0) / 1000)
const nextMidUtcSec = Math.floor(Date.UTC(2026, 10, 2, 5, 1, 0) / 1000)

const dstStdout = [
  `${fajrUtcSec} -0500`,
  `${dhuhrUtcSec} -0500`,
  `${asrUtcSec} -0500`,
  `${maghribUtcSec} -0500`,
  `${ishaUtcSec} -0500`,
  `${yIshaUtcSec} -0400`,
  `${tFajrUtcSec} -0500`,
  `${nextMidUtcSec} -0500`
].join("\n")

const resolvedDst = Model.parseResolvedSchedule(dstReq.keys, dstStdout)
assert.ok(resolvedDst)
// At 09:45 UTC (04:45 EST, after fall-back), even if stale tzOffsetMinutes was -240,
// nextPrayer uses resolvedDst.Fajr (-0500 -> 10:35 UTC) rather than -0400 (09:35 UTC)!
const dstCheckNow = new Date(Date.UTC(2026, 10, 1, 9, 45, 0))
const dstNext = Model.nextPrayer(parsedToday, parsedTomorrow, dstCheckNow, -240, resolvedDst)
assert.strictEqual(dstNext.key, "Fajr")
assert.strictEqual(dstNext.offsetMinutes, -300)
assert.strictEqual(dstNext.at.toISOString(), "2026-11-01T10:35:00.000Z")

const dstPrev = Model.previousPrayerAt(parsedToday, dstCheckNow, -240, resolvedDst)
assert.strictEqual(dstPrev.toISOString(), "2026-10-31T23:17:00.000Z")

const dstMidMs = Model.msUntilNextMidnight(dstCheckNow, -240, resolvedDst)
assert.strictEqual(dstMidMs, Date.UTC(2026, 10, 2, 5, 1, 0) - dstCheckNow.getTime())

// 15. Options resolvers & savedCities
assert.strictEqual(Model.resolveMethodId({}), "auto")
assert.strictEqual(Model.resolveMethodId({ methodId: "21" }), "21")
assert.strictEqual(Model.resolveMethodId({ methodId: "999" }), "auto")
assert.strictEqual(Model.resolveAsrSchool({}), 0)
assert.strictEqual(Model.resolveAsrSchool({ asrSchool: "1" }), 1)
assert.strictEqual(Model.resolveHour24({}), true)
assert.strictEqual(Model.resolveHour24({ hour24: false }), false)
assert.strictEqual(Model.resolveBarStyle({}), "name-time")
assert.strictEqual(Model.resolveBarStyle({ barStyle: "name-countdown" }), "name-countdown")
assert.strictEqual(Model.resolveBarStyle({ barStyle: "invalid" }), "name-time")
assert.strictEqual(Model.resolvePreAlertMinutes({}), 10)
assert.strictEqual(Model.resolvePreAlertMinutes({ preAlertMinutes: 5 }), 5)
assert.strictEqual(Model.resolvePreAlertMinutes({ preAlertMinutes: 42 }), 10)
assert.strictEqual(Model.resolvePreAlertNotify({ preAlertNotify: true }), true)

assert.strictEqual(
  Model.timingsUrl("27-12-2026", 31.6295, -7.9811, "Africa/Casablanca", "4", 1),
  "https://api.aladhan.com/v1/timings/27-12-2026?latitude=31.6295&longitude=-7.9811&method=4&school=1&timezonestring=Africa%2FCasablanca"
)

let cities = Model.upsertSavedCity([], { name: "Marrakech", country: "Morocco", latitude: 31.6295, longitude: -7.9811, timezone: "Africa/Casablanca" })
cities = Model.upsertSavedCity(cities, { name: "Paris", country: "France", latitude: 48.8566, longitude: 2.3522, timezone: "Europe/Paris" })
assert.strictEqual(cities.length, 2)
assert.strictEqual(cities[0].name, "Paris")
assert.strictEqual(Model.parseSavedCities({ savedCities: cities }).length, 2)

// 16. Timeline & daytime helpers
assert.strictEqual(Model.minutesOfDay("12:30"), 750)
assert.strictEqual(Model.dayFraction("12:00"), 0.5)
assert.strictEqual(Model.isDaytime(parsedToday, new Date(Date.UTC(2026, 11, 27, 13, 0, 0)), 0), true)
assert.strictEqual(Model.isDaytime(parsedToday, new Date(Date.UTC(2026, 11, 27, 20, 0, 0)), 0), false)
assert.strictEqual(Model.relativeDeltaMinutes("15:26", 13 * 60 + 26, false), 120)
assert.strictEqual(Model.relativeDeltaMinutes("05:35", 20 * 60 + 35, true), 540)
assert.strictEqual(Model.prayerGlyph("Fajr"), "\u{F059C}")
assert.strictEqual(Model.prayerGlyph("Sunrise"), "\u{F059C}")
assert.strictEqual(Model.prayerGlyph("Dhuhr"), "\u{F0599}")
assert.strictEqual(Model.prayerGlyph("Asr"), "\u{F0599}")
assert.strictEqual(Model.prayerGlyph("Maghrib"), "\u{F0594}")
assert.strictEqual(Model.prayerGlyph("Isha"), "\u{F0594}")

console.log("All Model.js tests passed.")
