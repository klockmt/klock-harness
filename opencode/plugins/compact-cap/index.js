// OpenCode plugin: automatic compaction starts at 400k tokens at the latest, for every provider's models.
// Every call re-reads the whole conversation, so 600k cost more; 400k keeps more context than the
// cheapest point, near 250k in a replay of recorded sessions.
// compaction.buffer cannot say this: a percentage moves with each model's window, and a token
// count is room kept free, so 400k would make a 432k model compact at 32k.
// This lowers the input limit of large models instead; smaller ones keep their own.
const COMPACT_AT = 400_000
// shortcut: assumes OpenCode's default compaction.buffer (15%), change both together.
const WINDOW = Math.round(COMPACT_AT / 0.85)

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
