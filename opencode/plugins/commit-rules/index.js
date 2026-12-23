// OpenCode plugin: runs hooks/commit-rules.sh before every shell call,
// the same hook Claude Code runs, so both agents follow one set of commit rules.
// The hook speaks Claude Code's hook JSON; this file translates both ways.
// Any error lets the command run: a hook must never block work by mistake.
import { spawnSync } from "node:child_process"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const defaultHook = join(dirname(fileURLToPath(import.meta.url)), "../../../hooks/commit-rules.sh")

// decide(command, session): the hook's deny reason, or null to let the command run
function decide(command, session) {
  const hook = process.env.COMMIT_RULES_HOOK || defaultHook
  const input = JSON.stringify({ session_id: session, tool_name: "Bash", tool_input: { command } })
  const res = spawnSync(hook, { input, encoding: "utf8", timeout: 10_000 })
  if (res.error || res.status !== 0 || !res.stdout.trim()) return null
  try {
    const out = JSON.parse(res.stdout).hookSpecificOutput
    return out?.permissionDecision === "deny" ? out.permissionDecisionReason || "Commit blocked." : null
  } catch {
    return null
  }
}

export default {
  id: "klock-harness.commit-rules",
  async setup(ctx) {
    await ctx.tool.hook("execute.before", (event) => {
      if (event.tool !== "shell") return
      const command = event.input?.command
      if (typeof command !== "string") return
      const reason = decide(command, String(event.sessionID ?? "none"))
      if (reason) throw new Error(reason)
    })
  },
}
