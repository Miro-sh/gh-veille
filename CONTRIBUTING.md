# Contributing to kestrel

Kestrel is two bash scripts and a SKILL.md. Small on purpose. Contributions that keep it small and sharp are welcome.

## What's actually useful

**Discovery keywords** — the `KEYWORDS` list in `toolwatch.sh` decides what new tools get found. If you notice a wave of repos the script misses (a new bug class getting popular, a new ecosystem like MCP servers), that's a good PR.

**Noise regex** — the `NOISE_RE` filter is never finished. If junk keeps landing in your `candidates.txt`, add the pattern. One rule: only add patterns you've actually seen produce false positives, not hypothetical ones.

**Watchlist seeds** — new entries for `tools-watchlist.txt` are welcome if the tool is genuinely maintained and does something the list doesn't cover yet. Don't add the 40th subdomain enumerator.

**Leak dorks** — new high-signal code searches for the dorks section in SKILL.md. A good dork finds real leaks with few false positives. If you have to wade through pages of garbage to find one hit, it's not a good dork.

**Trust heuristics** — the author-age check is a first pass, nothing more. Ideas for better signals (release-only repos, binary-without-source detection, copied README fingerprints) are very welcome.

**Org-watch signals** — `orgwatch.sh` tracks repos and members. There's more to watch: new gists from members, org description changes, renamed repos. If you add one, it must feed the diff, not just print more lines.

## The skill format

`SKILL.md` follows the agent-skills convention used by opencode and Claude Code. The frontmatter is the whole contract:

```yaml
---
name: kestrel
description: <what it does AND when the agent should load it>
---
```

Two things to know before touching it:

- **The description is the trigger.** Agents read the name and description to decide whether to load the skill. Front-load real keywords a user would actually type ("xss scanner", "bug bounty", "recon"). If you rewrite the description to sound prettier and strip the keywords, the skill silently stops loading.
- **The body is instructions, not docs.** It tells the agent what to run and in what order. Keep commands copy-pasteable. Prose explains why, briefly. If a section doesn't change what the agent does, cut it.

## Style rules for the scripts

- Plain bash, `set -uo pipefail`, no external deps beyond `gh` itself. Everything parses through `gh --jq` — no jq, no python, no node.
- Respect the rate limits. 2s sleep between search calls, 0.3s between core API calls. A script that gets the user throttled is a bug.
- Silent on no-change. The whole point of kestrel is diffing: if nothing moved, the output should be one line. Don't add chatter.
- State files are append- and diff-friendly. TSV for tabular data, one entry per line for lists. No JSON blobs you can't `comm`.
- `bash -n` must pass. Run shellcheck if you have it.
- Env vars stay namespaced: `KESTREL_DIR`, `KESTREL_NOTIFY`, and anything new gets the `KESTREL_` prefix too.

## Testing a change

```bash
# fresh state, full run — first run is always a baseline
KESTREL_DIR=/tmp/kestrel-test ./scripts/toolwatch.sh
KESTREL_DIR=/tmp/kestrel-test ./scripts/orgwatch.sh projectdiscovery

# second run must be quiet (or show only real changes)
KESTREL_DIR=/tmp/kestrel-test ./scripts/toolwatch.sh
```

If your change touches discovery, test it against a 7-day window and paste the before/after candidate count in the PR. Numbers beat adjectives.

## Process

Open an issue first if the change is big or if you're unsure it fits. Small stuff (keyword, regex, dork, watchlist entry) can go straight to a PR. One change per PR — a regex tweak and a new phase don't belong in the same commit.

Keep the tone of the docs as they are: dry, direct, no marketing voice. If a sentence could appear on a landing page, rewrite it.
