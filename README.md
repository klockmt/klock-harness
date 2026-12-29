# klock-harness

A personal AI coding setup. This is what it runs:

- **[OpenCode](https://opencode.ai)** is the agent used day to day. It reaches
  Claude models through its `claude-agent` provider.
- **Claude Code** is only that provider's backend. It has to be installed and
  signed in; the installer does not configure it.
- One command installs the configuration: global rules, a commit hook, plugins,
  MCP servers and skills. The third-party tools come with it only if you ask.

It is one person's setup, published as it is used. Take what fits.

```sh
npx klock-harness --dry-run   # show what would change
npx klock-harness             # show it, ask, then do it
```

## What OpenCode gets

| | |
|-|-|
| Rules | `~/.config/opencode/AGENTS.md` |
| Commit rules | plugin `commit-rules` |
| Commit style | skill `commit-style` |
| Bilibili and Xiaohongshu | skill `bili-xhs`: search and read both without an account |
| Plan interview | skill `grill-me`: type `/grill-me` and it questions your plan until nothing is left open |
| MCP servers | [context7](https://context7.com) (library docs), [Parallel Search](https://parallel.ai) (web), [Exa](https://exa.ai) (web, fallback); all remote |
| Compaction | plugin `compact-cap`: at 400k tokens; models with a smaller window near the end of their own; plugin `compact-idle`: large Claude sessions after 50 idle minutes |
| Unused tools, failure loops | plugin `token-eco` |
| Messages between sessions | npm plugin [`opencode-session-comms`](https://github.com/giannisCKS/opencode-session-comms), pinned |
| Claude plan usage | npm plugin [`opencode-cc-usage`](https://github.com/klockmt/opencode-cc-usage), pinned: footer and `/claude-usage` |
| Browser | `playwright-cli` on the system Chromium, if your shell exports `PLAYWRIGHT_MCP_EXECUTABLE_PATH=/usr/bin/chromium` |

`grill-me`, and the `grilling` skill it calls, are unmodified copies from
[mattpocock/skills](https://github.com/mattpocock/skills) (MIT), commit
`688f28b`. The agent can also start `grilling` by itself when you ask to be
grilled.

Four plugins live in this repo:

- **commit-rules** refuses the first `git commit` of a session and shows the
  commit rules, so the message gets written by them. It always refuses
  attribution trailers and identity overrides. It also holds every `git push`
  once, with a list of what to review in its commits; the same command goes
  through when run again within 30 minutes. If the hook itself fails, the
  command goes through.
- **compact-cap** lowers the input limit of models with a very large window and
  turns off OpenCode's own cap for Claude models.
- **compact-idle** compacts a Claude session of 150k tokens or more once it has
  been idle for 50 minutes, just before its prompt cache expires, so coming back
  does not write the whole conversation to the cache again. Restarting OpenCode
  forgets the wait.
- **token-eco** leaves tools that a repository's sessions never use out of new
  sessions, and adds a note when the same failure comes back a third time in one
  turn. It never blocks anything. See [below](#token-eco).

## The tools around it

`--tools` installs the ones that are missing and connects them to OpenCode.

| Tool | What for | Comes from |
|------|----------|------------|
| [ai-memory](https://github.com/akitaonrails/ai-memory) | memory between sessions | AUR `ai-memory-bin` |
| [rtk](https://github.com/rtk-ai/rtk) | rewrites shell commands to versions with shorter output | AUR `rtk-bin` |
| graphify | turns a codebase or documents into a graph to query (`/graphify`) | uv, `graphifyy` |
| [anydoc](https://github.com/firecrawl/anydoc) | documents to Markdown | npm, `@firecrawl/anydoc` |
| markitdown | fallback for files anydoc refuses | uv, `markitdown` without its audio extra |
| [playwright-cli](https://github.com/microsoft/playwright-cli) | browser automation from the shell | npm, `@playwright/cli` |
| [context-mode](https://github.com/mksglu/context-mode) | keeps large outputs out of the conversation, in a searchable index | OpenCode plugin from npm, `context-mode` |
| [security-audit](https://github.com/cloudflare/security-audit-skill) | skill: security questions, the review of a change, or the audit of a whole codebase | its repo (MIT), copied at a fixed commit |

security-audit starts many agents for a full audit; its README gives the cost and
advises a container for code you do not trust. The installer never updates the
copy: to get the commit of a newer klock-harness, delete
`~/.config/opencode/skills/security-audit` and run `--tools` again.

The setup also uses [gitleaks](https://github.com/gitleaks/gitleaks) before a
push and [freeLLMapi](https://github.com/tashfeenahmed/freellmapi), a local
gateway to free models. The installer does not touch either.

## How it fits together

```mermaid
flowchart TB
    oc["OpenCode session<br/>Claude models via claude-agent"]

    subgraph prompt["System prompt"]
        rules["AGENTS.md<br/>global rules"]
        skills["skills<br/>~/.config/opencode/skills · ~/.agents/skills"]
    end

    subgraph plugins["Plugins"]
        pcommit["commit-rules"]
        prtk["rtk"]
        pmem["ai-memory"]
        pctx["context-mode"]
        pcap["compact-cap · compact-idle"]
        peco["token-eco"]
    end

    subgraph mcp["MCP servers"]
        remote["context7 · Parallel Search · Exa"]
        local["ai-memory bridge"]
    end

    shell["programs in the shell<br/>playwright-cli · anydoc · markitdown"]
    memory[("memory between sessions")]
    index[("index of large outputs")]

    prompt --> oc
    oc --> plugins
    oc --> mcp
    oc --> shell
    pmem --> memory
    local --> memory
    pctx --> index
    memory -. "handoff at session start" .-> prompt
```

One shell command passes through the plugins in this order. Only rtk rewrites
it; only commit-rules and context-mode can refuse it.

```mermaid
sequenceDiagram
    participant OC as OpenCode
    participant CR as commit-rules
    participant RTK as rtk
    participant CM as context-mode
    participant AM as ai-memory
    participant TE as token-eco

    OC->>CR: before the command
    CR-->>OC: refuse the session's first git commit, with the rules,<br/>and hold each git push for a review
    OC->>RTK: before the command
    RTK-->>OC: a shorter version (git status → rtk git status)
    OC->>CM: before the command
    CM-->>OC: allow, or refuse and name a better call
    OC->>AM: record it
    Note over OC: the command runs
    OC->>CM: after the command
    CM-->>OC: large output goes to the index, the relevant part comes back
    OC->>TE: after the command
    TE-->>OC: a note, if the same failure came back three times
    OC->>AM: record the result
```

## Install

Needs Linux or macOS, `bash`, `jq` and, for `npx`, Node 18 or later. token-eco
also needs [Rust](https://rustup.rs) and stays idle without it. It is used and
tested on Arch Linux; macOS is untested.

```sh
npx klock-harness
```

It lists every change, with the values it adds or removes, and asks first. Your
own settings, plugins, servers and hooks are kept: JSON files are merged, never
replaced. The first time it changes a file, the old one is kept next to it as
`NAME.pre-harness`. Running it again changes nothing that is already in place.

The files are copied to `~/.local/share/klock-harness` (or under
`$XDG_DATA_HOME`), because npx's cache can vanish. Do not edit that copy: the
next version replaces it. To change things, use a clone, which is linked in
place, so an edit takes effect at once:

```sh
git clone https://github.com/klockmt/klock-harness
klock-harness/install.sh
```

After pulling, run `install.sh` again: it picks up new settings, and has
token-eco's program built again if its source changed.

### Options

| Option | What it does |
|--------|--------------|
| `-n`, `--dry-run`, `DRY_RUN=1` | Only show what would change. |
| `-y`, `--yes` | Do not ask. Without a terminal and without this, nothing changes. |
| `--agents FILE`, `KLOCK_HARNESS_AGENTS=FILE` | Link OpenCode's rules to your own file. |
| `--tools` | Also install the third-party tools above. |
| `--tailscale` | Move OpenCode's server to this machine's Tailscale address, to reach it from a phone. It restarts the server. |

**Rules.** With `--agents`, OpenCode's rules link to your file. Without it, rules
already in place stay, and if only Claude Code has some, OpenCode's link to them.
With no rules at all, a copy of [AGENTS.example.md](AGENTS.example.md) goes in;
it is yours to edit.

**Tools.** Two of them are packaged only for Arch (AUR) and installed with `paru`
or `yay`, which ask for their own confirmation and password. On other systems
the installer says where to get them.
OpenCode, Chromium, `npm` and `uv` are not installed for you: when one is
missing, the plan says what is skipped. Install it and run this again.

### From a script

One line, no questions, for a dotfiles post-install. The version is pinned:

```sh
npx --yes klock-harness@0.2.0 --yes --agents "$HOME/path/to/AGENTS.md"
```

From a clone: `path/to/klock-harness/install.sh --yes --agents FILE`. Both obey
`DRY_RUN=1`. The exit code is not 0 when something failed.

### Settings that may surprise you

- OpenCode hides five skills that need Claude's own apps: `built-in-browser`,
  `chrome-browser`, `computer-use`, `docs` and `google-workspace`. A skill of
  yours with one of these names is hidden too: remove its line from
  `permissions` in `opencode.json`. The installer adds it again on a later run.
- An `opencode.jsonc` stops the installer: it only edits plain JSON.

## token-eco

It was a package of its own up to version 0.1.1; the installer replaces that
entry. What it learned is kept: the state is still in `~/.local/state/token-eco`
and the `TOKEN_ECO_*` variables still work.

A tool is left out of new sessions in a repository after 10 prompts without use
over at least 2 sessions, or 5 sessions without use. A tool that worked there
once stays for good, and the basic tools are never left out.

```sh
eco=~/.local/share/klock-harness/token-eco/bin/token-eco   # in a clone: token-eco/bin/token-eco
$eco status              # inside a repository: what is left out, and why
$eco restore websearch   # give a tool back for good (all, without names)
```

The plugin builds this program with `cargo` the first time OpenCode loads it. A
program at `TOKEN_ECO_BIN` or `~/.local/bin/token-eco` is used instead of
building one. It stores tool names, counts and hashes, never a command, an
output or a prompt. The expected saving is small, about 1-2% of cost, and not
measured yet.

The two ideas come from Microsoft's
[TokenEconomizer](https://github.com/microsoft/TokenEconomizer) (MIT); this is a
separate implementation.

It is on trial until 2027-01-20 and goes if it does not save at least 1%. In a
clone, `node token-eco/report/report-sessions.mjs --days 30` prints what the
sessions of that period cost, read from OpenCode's own database.

## Undo

Settings first, files last, so nothing points at a missing file meanwhile.

1. If you changed nothing in them since, put the old settings back:

   ```sh
   for f in ~/.config/opencode/opencode.json ~/.config/opencode/cli.json; do
       if [ -e "$f.pre-harness" ]; then mv "$f.pre-harness" "$f"; fi
   done
   ```

   A file without a `.pre-harness` was created by the installer. In that case,
   or to keep later changes, edit it instead: remove the entries that contain `klock-harness`, the two
   npm plugins and `-opencode.provider.claude-context-caps` from the `plugins`
   lists.
2. Remove the links, then bring back rules that were set aside, if any:

   ```sh
   rm ~/.config/opencode/skills/{commit-style,bili-xhs,grill-me,grilling}
   f=~/.config/opencode/AGENTS.md
   if [ -e "$f.pre-harness" ]; then mv -f "$f.pre-harness" "$f"; fi
   ```

3. Remove the files: `rm -r ~/.local/share/klock-harness`, and
   `~/.local/state/token-eco` for what token-eco learned and
   `~/.local/state/klock-harness` for the commit hook's marks.

Tools installed with `--tools` stay; remove them with the package manager in the
table above, and security-audit with `rm -r ~/.config/opencode/skills/security-audit`.

### Claude Code, after version 0.1.0

Up to 0.1.0 the installer also configured Claude Code. Later versions neither
update nor remove that. To take it out, by hand:

- in `~/.claude/settings.json`: the `rtk hook claude` and `commit-rules.sh`
  hooks, `autoMemoryEnabled` and the two `PLAYWRIGHT_MCP_*` variables;
- `~/.claude/CLAUDE.md`, if it is a link to your rules file;
- `claude plugin uninstall context-mode@context-mode` and
  `claude plugin uninstall ai-memory@ai-memory`;
- the skills in `~/.claude/skills`: run this installer first, with `--tools` if
  you used it, so OpenCode has its own.

## Checks

```sh
./check.sh    # every test: installer, npm package, hook, skill script, plugins, token-eco
```

It needs Node, `jq`, `npm`, `script` (util-linux) and Rust. The installer tests
use a throwaway HOME and fake programs, and one of them packs the npm package
and runs it with `npx`.

[docs/PITFALLS.md](docs/PITFALLS.md) lists the bugs found so far and the rule
each one left. [docs/STATUS.md](docs/STATUS.md) says what was checked, how, and
what was not.

## License

MIT, see [LICENSE](LICENSE).
