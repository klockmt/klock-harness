---
name: commit-style
description: Write Conventional Commits messages in the user's style (terse, intent over diff, imperative, 72-char cap, body only for the why or breaking changes). Use for "write a commit", "commit message", "/commit-style", or when changes are staged and the user asks to commit. Generates the message; runs git only when the user or their rules ask for the commit.
---

Write commit messages terse and exact. Conventional Commits format. No fluff. Why over what.

## Rules

**Subject line:**
- `<type>(<scope>): <imperative summary>`. `<scope>` optional.
- Types: `feat`, `fix`, `refactor`, `perf`, `docs`, `test`, `chore`, `build`, `ci`, `style`, `revert`
- Lowercase after the colon, unless the project convention says otherwise.
- Imperative mood: "add", "fix", "remove". Not "added", "adds", "adding".
- Aim for 50 characters. Hard cap 72.
- No trailing period. English.
- One topic per commit. If the staged diff mixes topics, say so and propose the split (stage hunks if needed).

**Breaking changes:** add `!` after the type or scope (`feat(api)!:`) and a `BREAKING CHANGE:` footer that says what breaks and how to migrate.

**Body (only if needed):**
- Skip entirely when the subject is self-explanatory.
- Add a body only for: the non-obvious *why*, breaking changes, migration notes, linked issues.
- Plain engineering prose. Wrap at 72. Bullets use `-`, never `*`.
- Issue references go last: `Closes #N`, `Refs #N`.

**Never in the message:**
- "This commit does X", "I", "we", "now", "currently". The diff says what.
- "As requested by...", or any credit line such as `Co-Authored-By`, `Assisted-by`, `Signed-off-by`. The user's rule forbids them.
- "Generated with Claude Code", session links, or any mention of AI, in any form, even if a tool or harness suggests it.
- Emoji.
- A file name that the scope already names.

**Auto-clarity:** always write a body for breaking changes, security fixes, data migrations, and reverts. Never compress these to subject-only. A future debugger needs the context.

**Boundaries:** this skill sets the message rules. Stage only the change being committed, and never amend unless the user asks. Run git commit only when the user or their rules (`AGENTS.md`, `CLAUDE.md`) ask for it. Otherwise output the message as a code block, ready to paste.

## Before every commit

- Run the repo's check (test suite or check script) first. If the repo has none, say so.
- Author and committer are the identity in `git config user.name` and `user.email`. Never pass `--author` or `-c user.*`, and never change them.
- Make many small commits, one per specific change.
- Read the final message once more and check it against the rules above: subject length, type, mood, no trailing period, no AI mention, no credit line.

To go back to verbose messages, the user says "stop commit-style" or "normal mode".

## Examples

Diff: new endpoint for user profile, body explains the why.
- Bad: `feat: add a new endpoint to get user profile information from the database`
- Good:
  ```
  feat(api): add GET /users/:id/profile

  Mobile client needs profile data without the full user payload
  to reduce LTE bandwidth on cold-launch screens.

  Closes #128
  ```

Diff: breaking API change.
  ```
  feat(api)!: rename /v1/orders to /v1/checkout

  BREAKING CHANGE: clients on /v1/orders must migrate to /v1/checkout
  before 2026-06-01. Old route returns 410 after that date.
  ```

Diff: one-line fix, no body needed.
  ```
  fix(parser): accept empty lines between records
  ```
