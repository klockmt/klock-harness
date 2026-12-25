// OpenCode plugin: compacts a large Claude session that sat idle, just before its prompt cache expires.
// Claude's cache lasts an hour here. Coming back later writes the whole conversation to it again; a summary
// made while the cache still works reads it cheaply, and leaves little to write.
// shortcut: timers live in memory, so a server restart forgets them; the session is then as costly as before.
const IDLE_MS = 50 * 60_000
const CACHE_MS = 58 * 60_000 // an hour, less the time the summary request takes to go out
const MIN_TOKENS = 150_000 // below this the summary costs more than the rewrite it avoids

// promptSize(tokens): the tokens the model read in one step
const promptSize = ({ input, cache }) => input + cache.read + cache.write

// isWorthCompacting(messages, now): the last step was large and is still in the cache
export function isWorthCompacting(messages, now) {
  const last = messages.findLast((m) => m.type === "assistant" || m.type === "compaction")
  if (!last?.tokens || last.type === "compaction") return false
  // A suspended computer delays the timer past the cache's life.
  return promptSize(last.tokens) >= MIN_TOKENS && now - last.time.created < CACHE_MS
}

export default {
  id: "klock-harness.compact-idle",
  async setup(ctx) {
    const timers = new Map() // session id -> timer, started again by every request

    async function compactIfWorth(sessionID) {
      timers.delete(sessionID)
      try {
        const session = await ctx.session.get({ sessionID })
        if (session.parentID) return // nobody comes back to a subagent
        if (!isWorthCompacting(await ctx.session.context({ sessionID }), Date.now())) return
        await ctx.session.compact({ sessionID })
      } catch (error) {
        console.error(`compact-idle: session ${sessionID} not compacted: ${error.message}`)
      }
    }

    await ctx.session.hook("context", ({ sessionID, model }) => {
      clearTimeout(timers.get(sessionID))
      timers.delete(sessionID)
      if (model.providerID !== "claude-agent") return // other providers' caches expire long before
      const timer = setTimeout(compactIfWorth, IDLE_MS, sessionID)
      timer.unref()
      timers.set(sessionID, timer)
    })
    return () => timers.forEach((timer) => clearTimeout(timer))
  },
}
