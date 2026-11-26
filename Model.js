.pragma library

// The scheduler's arithmetic, kept apart from QML so it can be tested without
// a compositor. Everything works in epoch milliseconds, the same units as
// Date.now() and the nextAt value stored in the service's state file.

var MIN_MINUTES = 1
var MAX_MINUTES = 480
var DEFAULT_MINUTES = 30
var SNOOZE_MINUTES = 5

function clampMinutes(value, fallback) {
  var minutes = Math.floor(Number(value))
  var base = Math.floor(Number(fallback))
  if (!isFinite(base) || base < MIN_MINUTES || base > MAX_MINUTES) base = DEFAULT_MINUTES
  if (!isFinite(minutes) || minutes <= 0) return base
  if (minutes < MIN_MINUTES) return MIN_MINUTES
  if (minutes > MAX_MINUTES) return MAX_MINUTES
  return minutes
}

// `omarchy bar set` stores every value as a string, so a boolean written as
// "false" must not read as truthy. Anything unrecognized keeps the fallback.
function boolSetting(value, fallback) {
  if (value === true || value === 1 || value === "true" || value === "1" || value === "on") return true
  if (value === false || value === 0 || value === "false" || value === "0" || value === "off") return false
  return fallback
}

function nextAtAfter(nowMs, minutes) {
  return Math.round(Number(nowMs)) + clampMinutes(minutes) * 60000
}

function remainingSeconds(nextAtMs, nowMs) {
  var next = Number(nextAtMs)
  var now = Number(nowMs)
  if (!isFinite(next) || !isFinite(now) || next <= 0) return 0
  return Math.max(0, Math.ceil((next - now) / 1000))
}

// The bar and tooltip speak in whole minutes; a 30-second remainder still
// counts as "1 min" rather than "0 min".
function minutesRemaining(remaining) {
  var seconds = Number(remaining)
  if (!isFinite(seconds) || seconds <= 0) return 0
  return Math.max(1, Math.ceil(seconds / 60))
}

function isOverdue(nextAtMs, nowMs) {
  var next = Number(nextAtMs)
  var now = Number(nowMs)
  return isFinite(next) && next > 0 && isFinite(now) && now >= next
}

// Used by the tests and by nothing that needs a locale: the panel formats
// its clock through Qt.locale so it follows the Omarchy language.
function clockTime(nextAtMs) {
  var next = Number(nextAtMs)
  if (!isFinite(next) || next <= 0) return ""
  var date = new Date(next)
  return pad(date.getHours()) + ":" + pad(date.getMinutes())
}

function pad(value) {
  var text = String(Math.max(0, Math.floor(Number(value))))
  return text.length < 2 ? "0" + text : text
}

if (typeof module !== "undefined") {
  module.exports = {
    MIN_MINUTES: MIN_MINUTES,
    MAX_MINUTES: MAX_MINUTES,
    DEFAULT_MINUTES: DEFAULT_MINUTES,
    SNOOZE_MINUTES: SNOOZE_MINUTES,
    clampMinutes: clampMinutes,
    boolSetting: boolSetting,
    nextAtAfter: nextAtAfter,
    remainingSeconds: remainingSeconds,
    minutesRemaining: minutesRemaining,
    isOverdue: isOverdue,
    clockTime: clockTime
  }
}
