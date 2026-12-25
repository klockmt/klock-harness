// Pure token and failure metrics for token-eco Step 0, shared by the session
// report and the benchmark runner. No I/O here.

// Price of each model family per token, in Opus input tokens. `api`: Anthropic's prices for the 5.5 and
// 5.6 models with the 1-hour cache OpenCode's Claude sessions use (2026-12). `subscription`: how fast
// tokens use up a plan's limits. Anthropic does not publish that: these are community measurements
// (2026-10), which fit this machine's own limit readings up to 2026-12-21. They can change unannounced.
// shortcut: Haiku's 5x API price above 100k tokens is not counted, add it if Haiku becomes a main model.
const API = { input: 1, cacheWrite: 2, cacheRead: 0.05, output: 5 }
const SUBSCRIPTION = { input: 1, cacheWrite: 1.25, cacheRead: 0.025, output: 5 }
export const COST_WEIGHTS = {
  opus: { api: API, subscription: SUBSCRIPTION },
  sonnet: { api: scaled(API, 0.5), subscription: scaled(SUBSCRIPTION, 0.68) },
  haiku: { api: scaled({ ...API, cacheRead: 0.1 }, 0.025), subscription: scaled(SUBSCRIPTION, 0.2) },
}

function scaled(weights, factor) {
  return Object.fromEntries(Object.entries(weights).map(([kind, weight]) => [kind, weight * factor]))
}

// stepUsage(tokens): flat usage from OpenCode's `tokens` shape
// ({ input, output, reasoning, cache: { read, write } }); missing fields are 0.
export function stepUsage(tokens) {
  const t = tokens ?? {}
  return {
    input: t.input ?? 0,
    output: t.output ?? 0,
    reasoning: t.reasoning ?? 0,
    cacheRead: t.cache?.read ?? 0,
    cacheWrite: t.cache?.write ?? 0,
  }
}

// addUsage(a, b): field-wise sum of two flat usages or costs
export function addUsage(a, b) {
  const sum = {}
  for (const key of Object.keys(a)) sum[key] = a[key] + (b[key] ?? 0)
  return sum
}

export const ZERO_USAGE = Object.freeze(stepUsage({}))

export const ZERO_COST = Object.freeze({ api: 0, subscription: 0 })

// cacheAwareCost(usage, modelID): { api, subscription } in Opus input tokens, e.g. 1000 cache reads
// on "opus" = { api: 50, subscription: 25 }. Zero for models without a Claude price.
export function cacheAwareCost(u, modelID = "") {
  const family = Object.keys(COST_WEIGHTS).find((name) => modelID.includes(name))
  if (!family) return { ...ZERO_COST }
  const price = (w) =>
    u.input * w.input + u.cacheWrite * w.cacheWrite + u.cacheRead * w.cacheRead + (u.output + u.reasoning) * w.output
  return { api: price(COST_WEIGHTS[family].api), subscription: price(COST_WEIGHTS[family].subscription) }
}

// contextSize(usage): tokens the model read in one step
export function contextSize(u) {
  return u.input + u.cacheRead + u.cacheWrite
}

// isToolFailure(part): a tool part that errored, or a shell call with exit != 0
export function isToolFailure(part) {
  const state = part?.state ?? {}
  if (state.status === "error") return true
  const exit = state.metadata?.exit
  return typeof exit === "number" && exit !== 0
}

// normalizeTarget(input): the command or path a call acted on, whitespace and
// digits folded so retries with new temp names or line numbers still match
export function normalizeTarget(input) {
  const raw = input?.command ?? input?.path ?? input?.filePath ?? input?.code ?? JSON.stringify(input ?? {})
  return String(raw).replace(/\s+/g, " ").replace(/\d+/g, "N").trim().slice(0, 200)
}

// failureFingerprint(part): "tool|target" for a failed call
export function failureFingerprint(part) {
  return `${part?.name ?? "?"}|${normalizeTarget(part?.state?.input)}`
}

// findLoops(parts, threshold): fingerprints that failed >= threshold times in
// one turn, with their counts. `parts` are the tool parts of that turn.
export function findLoops(parts, threshold) {
  const counts = new Map()
  for (const part of parts.filter(isToolFailure)) {
    const key = failureFingerprint(part)
    counts.set(key, (counts.get(key) ?? 0) + 1)
  }
  return [...counts].filter(([, n]) => n >= threshold).map(([fingerprint, count]) => ({ fingerprint, count }))
}
