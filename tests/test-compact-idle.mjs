// Tests for opencode/plugins/compact-idle with a fake session API and a fake clock.
// Run: node tests/test-compact-idle.mjs
import { mock } from "node:test"
import plugin from "../opencode/plugins/compact-idle/index.js"

const MINUTE = 60_000
let fails = 0
const check = (name, got, want) => {
  if (got === want) return console.log(`ok    ${name}`)
  console.log(`FAIL  ${name}: want ${want}, got ${got}`)
  fails++
}

// FakeSessions: one session whose last step read `size` tokens; counts compactions.
class FakeSessions {
  compactions = 0
  constructor({ size = 200_000, parentID, lastType = "assistant" } = {}) {
    Object.assign(this, { size, parentID, lastType })
  }
  hook = async (_name, callback) => void (this.onRequest = callback)
  get = async () => ({ parentID: this.parentID })
  context = async () => [{ type: this.lastType, time: { created: this.lastRequest }, tokens: { input: 0, cache: { read: this.size, write: 0 } } }]
  compact = async () => void this.compactions++
  request(providerID = "claude-agent") {
    this.lastRequest = Date.now()
    this.onRequest({ sessionID: "s1", model: { providerID } })
  }
}

// started(options): a loaded plugin whose session just made a request
async function started(options, providerID) {
  const sessions = new FakeSessions(options)
  sessions.stop = await plugin.setup({ session: sessions })
  sessions.request(providerID)
  return sessions
}
async function wait(minutes) {
  mock.timers.tick(minutes * MINUTE)
  for (let i = 0; i < 10; i++) await Promise.resolve()
}
// compactedAfter(minutes, options): how many compactions an idle session got
async function compactedAfter(minutes, options, providerID) {
  const sessions = await started(options, providerID)
  await wait(minutes)
  return sessions.compactions
}

mock.timers.enable({ apis: ["setTimeout", "Date"], now: 0 })

check("a large idle session is compacted once at 50 minutes", await compactedAfter(51), 1)
check("not before 50 minutes", await compactedAfter(49), 0)
check("a small session is left alone", await compactedAfter(51, { size: 149_999 }), 0)
check("a subagent's session is left alone", await compactedAfter(51, { parentID: "s0" }), 0)
check("a session that ends in a summary is left alone", await compactedAfter(51, { lastType: "compaction" }), 0)
check("other providers are left alone", await compactedAfter(51, {}, "openai"), 0)

const active = await started()
await wait(40)
active.request()
await wait(40)
check("a new request starts the wait again", active.compactions, 0)
await wait(11)
check("and the session is compacted after it", active.compactions, 1)

const suspended = await started()
suspended.lastRequest -= 120 * MINUTE
await wait(51)
check("a timer delayed past the cache's life does nothing", suspended.compactions, 0)

const unloaded = await started()
unloaded.stop()
await wait(51)
check("an unloaded plugin does nothing", unloaded.compactions, 0)

console.log(fails ? `${fails} test(s) failed` : "all tests passed")
process.exit(fails ? 1 : 0)
