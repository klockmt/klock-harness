// Tests for opencode/plugins/commit-rules with a stub OpenCode context.
// Run: node tests/test-commit-rules-plugin.mjs
import { mkdtempSync, rmSync, writeFileSync, existsSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"

const harness = join(dirname(fileURLToPath(import.meta.url)), "..")
const pluginFile = join(harness, "opencode/plugins/commit-rules/index.js")
const tmp = mkdtempSync(join(tmpdir(), "oc-plugin-"))
process.on("exit", () => rmSync(tmp, { recursive: true, force: true }))
writeFileSync(join(tmp, "SKILL.md"), "RULES-MARKER\n")
process.env.COMMIT_RULES_FILE = join(tmp, "SKILL.md")
process.env.COMMIT_RULES_STATE = join(tmp, "state")

let fails = 0
const ok = (name) => console.log(`ok    ${name}`)
const fail = (name, why = "") => { console.log(`FAIL  ${name}${why ? ": " + why : ""}`); fails++ }

if (!existsSync(pluginFile)) {
  fail("plugin file exists", pluginFile)
  console.log("1 test(s) failed")
  process.exit(1)
}
const plugin = (await import(pathToFileURL(pluginFile).href)).default

// load(): run setup with a stub context; returns the execute.before callback
async function load() {
  const hooks = []
  await plugin.setup({ tool: { hook: async (name, cb) => hooks.push([name, cb]) } })
  return hooks
}
// outcome(cb, tool, command, session): "allow", or "deny: <message>"
async function outcome(cb, tool, command, session) {
  try {
    await cb({ tool, input: { command }, sessionID: session })
    return "allow"
  } catch (e) {
    return `deny: ${e.message}`
  }
}
async function expect(name, want, cb, tool, command, session) {
  const got = await outcome(cb, tool, command, session)
  if (got.split(":")[0] === want) ok(name); else fail(name, `want ${want}, got ${got.slice(0, 80)}`)
  return got
}

const hooks = await load()
if (typeof plugin.id === "string" && plugin.id) ok("plugin has an id"); else fail("plugin has an id")
if (hooks.length === 1 && hooks[0][0] === "execute.before") ok("one execute.before hook"); else fail("one execute.before hook", JSON.stringify(hooks.map((h) => h[0])))
const cb = hooks[0][1]

const first = await expect("first git commit in a session is denied", "deny", cb, "shell", 'git commit -m "fix(x): y"', "s1")
if (first.includes("RULES-MARKER")) ok("deny message carries the rules"); else fail("deny message carries the rules")
await expect("second commit in the same session passes", "allow", cb, "shell", 'git commit -m "fix(x): y"', "s1")
await expect("a new session is denied again", "deny", cb, "shell", "git commit -m z", "s2")
await expect("non-commit shell command passes", "allow", cb, "shell", "git status", "s3")
await expect("other tools are ignored", "allow", cb, "read", "git commit -m z", "s4")
await expect("attribution trailer is denied", "deny", cb, "shell", 'git commit -m x -m "Co-Authored-By: a <b@c>"', "s5")
await expect("attribution trailer is still denied on retry", "deny", cb, "shell", 'git commit -m x -m "Co-Authored-By: a <b@c>"', "s5")
const push = await expect("git push is denied for a review", "deny", cb, "shell", "git push", "s8")
if (push.includes("git log")) ok("push message says how to list the commits"); else fail("push message says how to list the commits")
await expect("the push passes after the review", "allow", cb, "shell", "git push", "s8")
await expect("missing command passes", "allow", cb, "shell", undefined, "s6")

process.env.COMMIT_RULES_HOOK = join(tmp, "no-such-hook.sh")
await expect("missing hook script fails open", "allow", cb, "shell", "git commit -m z", "s7")
delete process.env.COMMIT_RULES_HOOK

if (fails === 0) console.log("all tests passed")
else { console.log(`${fails} test(s) failed`); process.exit(1) }
