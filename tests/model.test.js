const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")

// Model.js carries a QML .pragma line, which is not JavaScript. Strip it and
// evaluate the rest so the same file the shell imports is what is tested.
function loadModel() {
  const source = fs
    .readFileSync(path.join(__dirname, "..", "Model.js"), "utf8")
    .replace(/^\.pragma library[^\n]*\n/, "")
  const module = { exports: {} }
  new Function("module", "exports", source)(module, module.exports)
  return module.exports
}

const Model = loadModel()

test("clampMinutes keeps values in range and replaces junk", () => {
  assert.equal(Model.clampMinutes(30), 30)
  assert.equal(Model.clampMinutes("45"), 45)
  assert.equal(Model.clampMinutes(0), Model.DEFAULT_MINUTES)
  assert.equal(Model.clampMinutes(-5), Model.DEFAULT_MINUTES)
  assert.equal(Model.clampMinutes(9999), Model.MAX_MINUTES)
  assert.equal(Model.clampMinutes("nope"), Model.DEFAULT_MINUTES)
  assert.equal(Model.clampMinutes(0, 20), 20)
})

test("boolSetting understands the strings `omarchy bar set` writes", () => {
  assert.equal(Model.boolSetting("true", false), true)
  assert.equal(Model.boolSetting("false", true), false)
  assert.equal(Model.boolSetting("1", false), true)
  assert.equal(Model.boolSetting("0", true), false)
  assert.equal(Model.boolSetting("on", false), true)
  assert.equal(Model.boolSetting("off", true), false)
  assert.equal(Model.boolSetting(true, false), true)
  assert.equal(Model.boolSetting(false, true), false)
  assert.equal(Model.boolSetting(undefined, true), true)
  assert.equal(Model.boolSetting("nonsense", true), true)
})

test("nextAtAfter counts forward in whole minutes", () => {
  assert.equal(Model.nextAtAfter(1000, 1), 61000)
  assert.equal(Model.nextAtAfter(1000, 30), 1801000)
})

test("remainingSeconds rounds up to the next whole second", () => {
  assert.equal(Model.remainingSeconds(61000, 1000), 60)
  assert.equal(Model.remainingSeconds(61000, 60500), 1)
  assert.equal(Model.remainingSeconds(61000, 61000), 0)
  assert.equal(Model.remainingSeconds(61000, 90000), 0)
  assert.equal(Model.remainingSeconds(0, 90000), 0)
})

test("minutesRemaining never reports zero while a second is left", () => {
  assert.equal(Model.minutesRemaining(0), 0)
  assert.equal(Model.minutesRemaining(1), 1)
  assert.equal(Model.minutesRemaining(60), 1)
  assert.equal(Model.minutesRemaining(61), 2)
  assert.equal(Model.minutesRemaining(1800), 30)
})

test("isOverdue compares against the wall clock", () => {
  assert.equal(Model.isOverdue(2000, 1999), false)
  assert.equal(Model.isOverdue(2000, 2000), true)
  assert.equal(Model.isOverdue(2000, 5000), true)
  assert.equal(Model.isOverdue(0, 5000), false)
})

test("clockTime pads hours and minutes", () => {
  const at = new Date(2026, 0, 2, 3, 4, 5).getTime()
  assert.equal(Model.clockTime(at), "03:04")
  assert.equal(Model.clockTime(0), "")
})
