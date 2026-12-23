#!/usr/bin/env node
// What real OpenCode sessions cost, and how often failures repeat (read-only): the numbers that decide
// whether token-eco stays. Usage: node report-sessions.mjs [--days 30] [--threshold 3] [--db path]
// Prints one JSON object. The database defaults to OpenCode's own, opened read-only.
import { homedir } from "node:os"
import { join } from "node:path"
import { parseArgs } from "node:util"
import { DatabaseSync } from "node:sqlite"
import { buildTurns, summarizeSessions } from "./lib/session-report.mjs"

// OpencodeSessionStore: the rows the report needs from opencode.db
export class OpencodeSessionStore {
  constructor(dbPath) {
    this.db = new DatabaseSync(dbPath, { readOnly: true })
  }
  // sessionsSince(ms): top-level and child sessions created after ms
  sessionsSince(ms) {
    return this.db.prepare("SELECT id, directory FROM session_v2 WHERE time_created >= ? ORDER BY time_created").all(ms)
  }
  messages(sessionID) {
    const rows = this.db.prepare("SELECT id, seq, type, data FROM session_message WHERE session_id = ?").all(sessionID)
    return rows.map((r) => ({ ...r, data: JSON.parse(r.data) }))
  }
  toolParts(sessionID) {
    const rows = this.db.prepare("SELECT message_id, data FROM session_part WHERE session_id = ? AND type = 'tool'").all(sessionID)
    return rows.map((r) => ({ ...r, data: JSON.parse(r.data) }))
  }
}

// loadSessionsIn(store, sinceMs, directory): [{ directory, turns }] created at or
// after sinceMs; with a directory, only sessions run in that folder
export function loadSessionsIn(store, sinceMs, directory) {
  return store.sessionsSince(sinceMs)
    .filter((s) => directory === undefined || s.directory === directory)
    .map((s) => ({
      directory: s.directory,
      turns: buildTurns(store.messages(s.id), store.toolParts(s.id)),
    }))
}

// loadSessions(store, days): [{ directory, turns }] for the last `days` days
export function loadSessions(store, days, now = Date.now()) {
  return loadSessionsIn(store, now - days * 86_400_000)
}

function main() {
  const { values } = parseArgs({
    options: {
      days: { type: "string", default: "30" },
      threshold: { type: "string", default: "3" },
      db: { type: "string", default: join(homedir(), ".local/share/opencode/opencode.db") },
    },
  })
  const days = Number(values.days)
  const summary = summarizeSessions(loadSessions(new OpencodeSessionStore(values.db), days), Number(values.threshold))
  console.log(JSON.stringify({ window_days: days, ...summary }, null, 2))
}

if (import.meta.url === `file://${process.argv[1]}`) main()
