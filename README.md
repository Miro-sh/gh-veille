# gh-veille

GitHub veille (monitoring) for security researchers and bug bounty hunters, built on the [`gh`](https://cli.github.com/) CLI.

Two jobs:

1. **Tooling veille** — track releases of the security tools you rely on, and discover new ones (XSS/SQLi/SSRF scanners, recon frameworks, CVE PoCs, WAF bypass...) the day they appear on GitHub.
2. **Target veille** — snapshot-diff a target org: new public repos, new members, new commits. A fresh repo is fresh attack surface; a leak dork hit is a potential report.

Everything is snapshot-based: each run diffs against the previous one and only shows you what is **new**.

## Contents

```
SKILL.md                  # full methodology — drop-in skill for opencode / Claude Code
scripts/gh-toolwatch.sh   # tooling veille: release tracking + new tool discovery
scripts/gh-veille.sh      # target veille: org snapshot + diff (repos, members)
```

## Requirements

- `gh` CLI, authenticated (`gh auth login`) — search API needs auth (30 req/min)
- bash, jq-free (uses `gh --jq`)

## Usage (standalone scripts)

```bash
# Tooling veille — run at the start of every session, or daily via cron
./scripts/gh-toolwatch.sh

# Target veille — baseline first, then diff on every run
./scripts/gh-veille.sh target-org            # first run = baseline
./scripts/gh-veille.sh target-org            # next runs = only what's new
```

State lives in `~/.local/share/gh-veille/` (override with `GH_VEILLE_DIR`):

```
tools/tools-watchlist.txt   # repos whose releases are tracked (edit freely)
tools/candidates.txt        # discovered tools pending your triage
tools/deltas/               # what changed, per run
orgs/<name>/snapshots/      # org state history
orgs/<name>/deltas/         # new/deleted repos & members, per run
```

### Optional alerts

Set `GH_VEILLE_NOTIFY` to any command — it gets the delta file path as `$1` when a run finds something:

```bash
export GH_VEILLE_NOTIFY='~/bin/notify.sh'   # ntfy.sh, Discord webhook, Slack, whatever
```

### Cron

```cron
0 9 * * *    /path/to/gh-veille/scripts/gh-toolwatch.sh
0 */6 * * *  /path/to/gh-veille/scripts/gh-veille.sh target-org
```

## Usage (as an AI agent skill)

`SKILL.md` follows the agent-skills format. Copy the folder into your skills directory:

```bash
# opencode
cp -r gh-veille ~/.config/opencode/skills/

# Claude Code
cp -r gh-veille ~/.claude/skills/
```

The agent will then run GitHub veille at the start of every security/bug bounty session: tool releases, new tool discovery, target org diffing, leak dorks, and star/watch hygiene.

## What the tool watchlist tracks (seeded)

nuclei, subfinder, httpx, katana, naabu, dnsx, chaos-client, uncover, ffuf, sqlmap, dalfox, XSStrike, commix, trufflehog, gitleaks, waybackurls, gf, httprobe, gau, uro, Arjun, meg, Amass, feroxbuster, ghauri, GraphQLmap, PayloadsAllTheThings, jwt_tool, linux-exploit-suggester, Rubeus — edit `tools-watchlist.txt` to taste.

## Notes & gotchas

- `gh search repos`: qualifiers inside the query string are silently ignored — the scripts use `--created` / `--stars` flags.
- Discovery filters: > 5 stars, non-empty description, noise regex (ctf/lab/tutorial/writeup...). Triage `candidates.txt` and unstar junk to keep your starred list useful.
- Interesting new repos get auto-starred; watch (`PUT /repos/{o}/{r}/subscription`) is what actually pushes GitHub notifications to you — use it sparingly, on 3-5 hot repos max.
- Deleted repos survive in forks. Check the network graph before they vanish.
- Authorized testing only. Verify scope before acting on any leak.
