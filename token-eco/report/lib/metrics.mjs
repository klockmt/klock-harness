// Pure token and failure metrics for token-eco Step 0, shared by the session
// report and the benchmark runner. No I/O here.

// Cache-aware cost in input-price units (Anthropic ratios: cache write 1.25x,
// cache read 0.1x, output 5x input). Reasoning is billed as output.
export const COST_WEIGHTS = { input: 1, cacheWrite: 1.25, cacheRead: 0.1, output: 5 }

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

// addUsage(a, b): field-wise sum of two flat usages
export function addUsage(a, b) {
  const sum = {}
  for (const key of Object.keys(a)) sum[key] = a[key] + (b[key] ?? 0)
  return sum
}

export const ZERO_USAGE = Object.freeze(stepUsage({}))

// cacheAwareCost(usage): cost in input-price units, e.g. 1000 cache reads = 100
export function cacheAwareCost(u) {
  const w = COST_WEIGHTS
  return u.input * w.input + u.cacheWrite * w.cacheWrite + u.cacheRead * w.cacheRead + (u.output + u.reasoning) * w.output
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
