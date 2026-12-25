// Tests for token-eco/report: metrics, session report and report loader.
// Run: node tests/test-token-eco-report.mjs
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"

const folder = join(dirname(fileURLToPath(import.meta.url)), "../token-eco/report")
const load = async (rel) => import(pathToFileURL(join(folder, rel)).href)
const metrics = await load("lib/metrics.mjs")
const report = await load("lib/session-report.mjs")
const { loadSessions } = await load("report-sessions.mjs")

let fails = 0
const check = (name, got, want) => {
  const [g, w] = [JSON.stringify(got), JSON.stringify(want)]
  if (g === w) console.log(`ok    ${name}`)
  else { console.log(`FAIL  ${name}: want ${w}, got ${g}`); fails++ }
}

// fixtures
const tokens = (input, output, read, write, reasoning = 0) => ({ input, output, reasoning, cache: { read, write } })
const shell = (command, exit) => ({ name: "shell", state: { status: "completed", input: { command }, metadata: { exit } } })
const errored = (name, path) => ({ name, state: { status: "error", input: { path } } })

// FakeSessionStore: in-memory stand-in for OpencodeSessionStore
class FakeSessionStore {
  constructor(sessions) { this.sessions = sessions; this.since = null }
  sessionsSince(ms) { this.since = ms; return this.sessions.map(({ id, directory }) => ({ id, directory })) }
  messages(id) { return this.sessions.find((s) => s.id === id).messages }
  toolParts(id) { return this.sessions.find((s) => s.id === id).parts }
}

// metrics
check("stepUsage fills missing fields", metrics.stepUsage({ input: 3 }), { input: 3, output: 0, reasoning: 0, cacheRead: 0, cacheWrite: 0 })
const usage = metrics.stepUsage(tokens(100, 10, 1000, 100, 10))
check("cost of an Opus step", metrics.cacheAwareCost(usage, "opus"), { api: 100 + 200 + 50 + 100, subscription: 100 + 125 + 25 + 100 })
check("Sonnet costs half of Opus on the API", metrics.cacheAwareCost(usage, "claude-sonnet-5-6").api, 225)
check("a model without a Claude price costs nothing", metrics.cacheAwareCost(usage, "big-pickle"), { api: 0, subscription: 0 })
check("contextSize sums the read side", metrics.contextSize(metrics.stepUsage(tokens(1, 50, 10, 100))), 111)
check("error status is a failure", metrics.isToolFailure(errored("read", "/a")), true)
check("shell exit 2 is a failure", metrics.isToolFailure(shell("make", 2)), true)
check("shell exit 0 is not a failure", metrics.isToolFailure(shell("make", 0)), false)
check("digits and spaces fold in fingerprints", metrics.failureFingerprint(shell("pytest  -k t1", 1)), metrics.failureFingerprint(shell("pytest -k t22", 1)))
check("findLoops counts repeats at the threshold",
  metrics.findLoops([shell("make", 1), shell("make", 1), shell("make", 1), shell("ls", 1)], 3),
  [{ fingerprint: "shell|make", count: 3 }])
check("findLoops ignores successes", metrics.findLoops([shell("make", 0), shell("make", 0), shell("make", 0)], 3), [])

// session report
const msg = (id, seq, type, data = {}) => ({ id, seq, type, data })
const messages = [
  msg("u1", 1, "user"), msg("a1", 2, "assistant", { model: { id: "opus" }, tokens: tokens(10, 5, 100, 0) }),
  msg("u2", 3, "user"), msg("a2", 4, "assistant", { model: { id: "opus" }, tokens: tokens(10, 5, 200, 0) }),
  msg("a3", 5, "assistant", { model: { id: "opus" }, tokens: tokens(10, 5, 300, 0) }),
]
const parts = [
  { message_id: "a1", data: shell("ls", 0) },
  { message_id: "a2", data: shell("make", 1) }, { message_id: "a2", data: shell("make", 1) },
  { message_id: "a3", data: shell("make", 1) },
]
const turns = report.buildTurns(messages, parts)
check("buildTurns splits at user messages", turns.map((t) => [t.steps.length, t.tools.length]), [[1, 1], [2, 3]])

const sum = report.summarizeSessions([{ directory: "/repo", turns }], 3)
check("summary counts", [sum.turns, sum.steps, sum.tool_calls, sum.tool_failures], [2, 3, 4, 3])
check("summary finds the loop turn", [sum.turns_with_loop, sum.loops], [1, [{ fingerprint: "shell|make", count: 3 }]])
check("summary mean context", sum.mean_context_per_step, 210)
check("summary tool use by project", sum.tool_use_by_project, { "/repo": { shell: 4 } })
check("cost in both units", sum.cost_units, { api: 135, subscription: 120 })
check("loop cost share", sum.loop_cost_share, { api: 0.7037, subscription: 0.6875 })

// loader
const store = new FakeSessionStore([{ id: "s1", directory: "/repo", messages, parts }])
const loaded = loadSessions(store, 2, 3 * 86_400_000)
check("loadSessions asks for the window", store.since, 86_400_000)
check("loadSessions builds turns", loaded.map((s) => [s.directory, s.turns.length]), [["/repo", 2]])

if (fails === 0) console.log("all tests passed")
else { console.log(`${fails} test(s) failed`); process.exit(1) }
