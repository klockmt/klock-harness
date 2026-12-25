// Builds the Step 0.1 report from OpenCode sessions: token use per step,
// tool failures, failure loops per turn, and tool use per project.
// Pure: rows come in, a plain object goes out.
import { ZERO_COST, ZERO_USAGE, addUsage, cacheAwareCost, contextSize, findLoops, isToolFailure, stepUsage } from "./metrics.mjs"

// buildTurns(messages, parts): splits one session into turns, each starting at
// a user message. messages: [{ id, seq, type, data }], parts: [{ message_id, data }]
export function buildTurns(messages, parts) {
  const partsByMessage = groupBy(parts, (p) => p.message_id)
  const turns = []
  for (const msg of [...messages].sort((a, b) => a.seq - b.seq)) {
    if (msg.type === "user" || turns.length === 0) turns.push({ steps: [], tools: [], cost: { ...ZERO_COST } })
    if (msg.type !== "assistant") continue
    const turn = turns[turns.length - 1]
    if (msg.data?.tokens) addStep(turn, stepUsage(msg.data.tokens), msg.data.model?.id)
    turn.tools.push(...(partsByMessage.get(msg.id) ?? []).map((p) => p.data))
  }
  return turns.filter((t) => t.steps.length > 0 || t.tools.length > 0)
}

function addStep(turn, usage, modelID) {
  turn.steps.push(usage)
  turn.cost = addUsage(turn.cost, cacheAwareCost(usage, modelID))
}

function groupBy(items, keyOf) {
  const groups = new Map()
  for (const item of items) groups.set(keyOf(item), [...(groups.get(keyOf(item)) ?? []), item])
  return groups
}

function turnUsage(turn) {
  return turn.steps.reduce(addUsage, { ...ZERO_USAGE })
}

function countTools(tools, into) {
  for (const t of tools) into[t.name] = (into[t.name] ?? 0) + 1
  return into
}

// summarizeSessions(sessions, threshold): sessions = [{ directory, turns }]
export function summarizeSessions(sessions, threshold) {
  const s = { sessions: sessions.length, turns: 0, steps: 0, usage: { ...ZERO_USAGE }, cost: { ...ZERO_COST }, loopCost: { ...ZERO_COST } }
  Object.assign(s, { toolCalls: 0, toolFailures: 0, turnsWithLoop: 0, loops: [], toolUse: {}, toolUseByProject: {} })
  for (const session of sessions) addSession(s, session, threshold)
  return finish(s)
}

function addSession(s, session, threshold) {
  const byProject = (s.toolUseByProject[session.directory] ??= {})
  for (const turn of session.turns) {
    const usage = turnUsage(turn)
    const loops = findLoops(turn.tools, threshold)
    s.turns += 1
    s.steps += turn.steps.length
    s.usage = addUsage(s.usage, usage)
    s.cost = addUsage(s.cost, turn.cost)
    s.toolCalls += turn.tools.length
    s.toolFailures += turn.tools.filter(isToolFailure).length
    countTools(turn.tools, s.toolUse)
    countTools(turn.tools, byProject)
    if (loops.length === 0) continue
    s.turnsWithLoop += 1
    s.loopCost = addUsage(s.loopCost, turn.cost)
    s.loops.push(...loops)
  }
}

const ratio = (a, b) => (b === 0 ? 0 : Math.round((a / b) * 10000) / 10000)

function finish(s) {
  return {
    sessions: s.sessions, turns: s.turns, steps: s.steps, usage: s.usage,
    cost_units: { api: Math.round(s.cost.api), subscription: Math.round(s.cost.subscription) },
    mean_context_per_step: Math.round(s.steps ? contextSize(s.usage) / s.steps : 0),
    tool_calls: s.toolCalls, tool_failures: s.toolFailures,
    failure_rate: ratio(s.toolFailures, s.toolCalls),
    turns_with_loop: s.turnsWithLoop, loop_turn_rate: ratio(s.turnsWithLoop, s.turns),
    loop_cost_share: { api: ratio(s.loopCost.api, s.cost.api), subscription: ratio(s.loopCost.subscription, s.cost.subscription) },
    loops: s.loops.sort((a, b) => b.count - a.count).slice(0, 20),
    tool_use: s.toolUse, tool_use_by_project: s.toolUseByProject,
  }
}
