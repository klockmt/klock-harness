# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-29

The setup is for OpenCode only from this version on.

### Added

- New OpenCode plugin `compact-idle`: a Claude session of 150k tokens or more is
  compacted after 50 idle minutes, while its prompt cache still works. You may come
  back to a summarized conversation.
- OpenCode gets the Exa MCP server (web search and fetch, no key needed) as the
  fallback for Parallel Search. The example rules say when to use it; a rules file
  of your own needs that line added.
- The commit hook holds every `git push` once, so its commits are reviewed
  first. The same command goes through when run again within 30 minutes.
- Skill `bili-xhs`: search and read Bilibili (videos, their numbers, the top
  comments) and Xiaohongshu (notes), without an account and with nothing to
  install. Not covered: Bilibili subtitles, which need an account.
- Skill `grill-me`, with the `grilling` skill it calls, from
  [mattpocock/skills](https://github.com/mattpocock/skills): type `/grill-me` and
  the agent questions your plan until nothing is left open.
- `--tools` also installs Cloudflare's
  [security-audit](https://github.com/cloudflare/security-audit-skill) skill, a
  copy at a fixed commit.

### Changed

- `--tools` puts the graphify and playwright-cli skills in `~/.agents/skills` and
  security-audit in `~/.config/opencode/skills`.
- OpenCode compacts at 400k tokens instead of 600k, on every provider's models.
  Models with a smaller window keep compacting near the end of their own. Replayed
  over real sessions, this cost about 5% less; what an earlier compaction does to
  the quality of answers is not measured.
- The `commit-style` skill also commits when your rules file asks for it, not only
  when you do.

### Removed

- **Breaking:** Claude Code is no longer configured: no rules link, commit hook, rtk hook,
  plugins, skills or settings. It stays the backend of OpenCode's `claude-agent`
  provider, which reads none of these. What an earlier version put in `~/.claude` stays
  there; the README says how to take it out.

### Fixed

- OpenCode loads this setup's `commit-style`, not an older copy synced from claude.ai.
  The four skills are now linked in `~/.config/opencode/skills`, and `opencode.json` no
  longer names `~/.claude/plugins/synced`: skills from plugins synced from claude.ai are
  gone from OpenCode. The old links are not used any more; remove them with
  `rm ~/.claude/skills/{commit-style,bili-xhs,grill-me,grilling}`.
- token-eco's session report used outdated prices (cache reads at twice their API
  price) and one price for every model. It now gives the cost per model family,
  both in API prices and in estimated use of a subscription's limits.
- token-eco: a compaction reuses the prompt cache again. The tools left out of a
  session came back in its compaction request, so the provider wrote the whole
  conversation to the cache again, which cost far more than the pruning saved.
- `--tools` no longer stops at rtk's question about sending usage statistics. It
  answers no; a choice you made before is kept (`rtk telemetry status`).

### Tested

- `./check.sh` on Arch Linux: installer, npm package, commit hook, plugins, skills
  and token-eco, in throwaway home folders.
- On the author's machine, in real OpenCode sessions: the held push, Exa, the
  `commit-style` and `grill-me` skills, and token-eco's cache fix. `bili-xhs` was
  tried on the real sites.
- `compact-idle` live, with a shorter wait and a smaller session than its defaults.
  The 400k compaction against a fake provider.
- Not tested: a real session that reaches 400k tokens, the real 50-minute wait, a
  switch to Exa after a real failure, `xhslink.com` links, a whole `grill-me`
  interview, and `--tools` on a fresh machine.

### Known issues

- The commit hook also holds a command that only mentions `git push`, for example
  inside a text it writes to a file. Running it again goes through.
- `compact-idle` forgets its timers when the OpenCode server restarts.
- token-eco's saving is not measured. The expected gain is about 1-2% of cost.
- token-eco stays idle without Rust, and the first session after an install can
  run without it while its program is built.
- macOS is untested.

## [0.1.0] - 2026-12-22

First version.

### Added

- Installer for the configuration of OpenCode and Claude Code: rules, the
  `commit-style` skill, the commit hook, plugins and MCP servers. It shows every
  change and asks first; `--yes` answers for scripts and `--dry-run` only shows.
- `--agents FILE` links both agents to a private rules file. Without one, rules
  already in place stay, and an example is copied when there are none.
- `--tools` installs the third-party tools and connects them to both agents. When
  Claude Code, OpenCode or Chromium is missing, it says what is skipped.
- `--tailscale` moves OpenCode's server to the machine's Tailscale address.
- token-eco, until now an npm package of its own (0.1.1). Its state folder and
  `TOKEN_ECO_*` variables are the same, and the old entry is replaced.
- `token-eco/report/report-sessions.mjs` (in the repo, not in the npm package)
  reports what recent sessions cost and how often failures repeat.
- `docs/PITFALLS.md` (in the repo, not in the npm package): bugs found, their
  cause, the rule each one left and the test that keeps it.
- `docs/STATUS.md` (same): what works, since when, and what was not checked.

### Fixed

- token-eco builds its program on a machine where rustup has no default
  toolchain. In 0.1.1 cargo refused to run there and the plugin stayed idle.

### Tested

- `./check.sh` on Arch Linux: installer, npm package, commit hook, plugins and
  token-eco, in throwaway home folders.
- The package from the npm registry, installed with `npx` in an empty home folder.
- On the author's machine: the installer over an existing setup, and the commit
  hook in a real OpenCode session.
- Not tested: `--tools` on a fresh machine, and the commit hook of this version in
  a real Claude Code session.

### Known issues

- token-eco's saving is not measured. The expected gain is about 1-2% of cost.
- token-eco stays idle without Rust, and the first session after an install can
  run without it while its program is built.
- macOS is untested.
