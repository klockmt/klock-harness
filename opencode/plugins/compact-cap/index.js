// OpenCode plugin: automatic compaction starts at 250k tokens at the latest.
// Every call re-reads the whole conversation. Replaying 203 recorded sessions, 250k cost least, about 11%
// under 600k; 150k can cost more than it saves, because each compaction rewrites the cache.
// compaction.buffer cannot say this: a percentage moves with each model's window, and a token
// count is room kept free, so 400k would make a 432k model compact at 32k.
// This lowers the input limit of large models instead; smaller ones keep their own.
const COMPACT_AT = 250_000
// shortcut: assumes OpenCode's default compaction.buffer (15%), change both together.
const WINDOW = Math.ceil(COMPACT_AT / 0.85)

export default {
  id: "klock-harness.compact-cap",
  async setup(ctx) {
    await ctx.model.transform((editor) => {
      for (const { providerID, id, limit } of editor.list()) {
        const window = Math.min(limit?.input ?? Infinity, limit?.context ?? Infinity)
        if (!Number.isFinite(window) || window <= WINDOW) continue
        editor.update(providerID, id, (model) => { model.limit.input = WINDOW })
      }
    })
  },
}
