# kestrel

The kestrel is the falcon that hovers in place, scanning the ground, before it drops on something. That's the whole idea: two bash scripts that watch GitHub so you don't have to. Built for bug bounty, useful for anyone in security who lives on `gh`.

What they do:

1. **toolwatch.sh** — watches the security tools you already use and tells you when one ships a new release. It also searches for newly created repos matching stuff like `xss scanner`, `sqli`, `cve poc`, `waf bypass`... and keeps the ones that don't look like student homework.
2. **orgwatch.sh** — snapshots a GitHub org (repo list + public members) and diffs against the last snapshot. A target publishing a new repo at 2am is fresh attack surface. A new public member is new gists to read. You want to know the same day, not next month.

Both scripts keep state on disk and only print what changed since the last run. No diff, no output, no noise.

## Layout

```
SKILL.md                  # the full methodology, formatted as an agent skill
scripts/toolwatch.sh   # tooling watch: release tracking + new tool discovery
scripts/orgwatch.sh      # target watch: org snapshot + diff
```

## Requirements

- `gh`, authenticated (`gh auth login`). Anonymous search is too rate-limited to be usable.
- bash. No jq dependency, everything goes through `gh --jq`.

## Running them

```bash
# tooling — I run this at the start of every session
./scripts/toolwatch.sh

# target — first run is a baseline, runs after that show the diff
./scripts/orgwatch.sh target-org
```

State goes to `~/.local/share/kestrel/` (set `KESTREL_DIR` to move it):

```
tools/tools-watchlist.txt   # repos tracked for releases — edit this, it's yours
tools/candidates.txt        # discovered tools waiting for your triage
tools/deltas/               # one file per run that found something
orgs/<name>/snapshots/      # org history
orgs/<name>/deltas/         # new/deleted repos and members, per run
```

### Alerts

If `KESTREL_NOTIFY` is set, the scripts call it with the delta file path as `$1` whenever a run finds something. Point it at anything — ntfy.sh, a Discord webhook, a script that beeps:

```bash
export KESTREL_NOTIFY='~/bin/notify.sh'
```

### Cron

```cron
0 9 * * *    /path/to/kestrel/scripts/toolwatch.sh
0 */6 * * *  /path/to/kestrel/scripts/orgwatch.sh target-org
```

## As an agent skill

`SKILL.md` follows the agent-skills format, so the whole folder drops into:

```bash
# opencode
cp -r kestrel ~/.config/opencode/skills/

# Claude Code
cp -r kestrel ~/.claude/skills/
```

After that the agent runs the veille at the start of each session: tool releases, new repos on your targets, leak dorks, and it keeps your starred list clean while at it.

## Seeded watchlist

nuclei, subfinder, httpx, katana, naabu, dnsx, chaos-client, uncover, ffuf, sqlmap, dalfox, XSStrike, commix, trufflehog, gitleaks, waybackurls, gf, httprobe, gau, uro, Arjun, meg, Amass, feroxbuster, ghauri, GraphQLmap, PayloadsAllTheThings, jwt_tool, linux-exploit-suggester, Rubeus. Edit `tools-watchlist.txt`, add your own.

## Things that bit me, so they don't bite you

- `gh search repos` silently ignores qualifiers written inside the query string. `stars:>20` in the query does nothing. Use the `--stars` and `--created` flags. I found out by starring 193 junk repos in one run.
- Discovery keeps repos with more than 5 stars and a description, and drops anything matching a noise regex (ctf, lab, tutorial, writeup, internship...). Some junk still gets through and gets auto-starred. Skim `candidates.txt` once in a while and unstar the garbage, otherwise your starred list turns into a landfill.
- Auto-star is a bookmark. If you want actual notifications, that's watch: `gh api repos/OWNER/REPO/subscription -X PUT -f subscribed=true`. Keep it to a handful of hot repos or your GitHub notifications become unreadable.
- Deleted repos live on in forks. If a target repo disappears, check the network graph before assuming it's gone.
- Code search only indexes default branches and files under 384KB. A dork that finds nothing doesn't mean the secret isn't in git history. Clone the repo and run trufflehog.
- Verify scope before touching anything a dork turns up. A vendor repo mentioning your target is usually out of scope and reporting it anyway is a fast way to annoy a triager.
- Authorized testing only, obviously.

## Don't run random PoCs

Fresh repos with few stars are exactly what malware authors use to target security people. Fake CVE PoCs with an infostealer inside are a known campaign pattern, and we're the demographic. The script applies a cheap trust heuristic: if the author's account is younger than 180 days, the candidate is flagged `SUS` in the delta and does not get auto-starred.

That filter is not a verdict, it's a hint. Before running anything from `candidates.txt`:

- Read the code. It's usually a PoC, it's short, you have no excuse.
- `grep -riE 'curl|wget|requests\.(get|post)|urllib|socket|base64|eval|exec|subprocess'` over the repo. A "XSS scanner" that beacons out is not a scanner.
- Watch for one giant blob: a 400-line single file, an obfuscated string, a binary release with no source.
- Check the author's history. Account created last week, one repo, PoC for a CVE dropped yesterday — close the tab.
- If you still want to run it: container or VM, no tokens in env, no SSH keys mounted, watch egress.
- Never pipe anything to bash. You knew that already.

## Contributing

Keywords, noise patterns, dorks, watchlist entries, better trust heuristics — see [CONTRIBUTING.md](CONTRIBUTING.md). Short version: keep it small, keep it quiet, one change per PR.

## License

MIT. Do what you want, don't run unaudited PoCs on your host and call it my fault.
