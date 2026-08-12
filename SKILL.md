---
name: kestrel
description: Kestrel — GitHub veille for security research and bug bounty via gh CLI — new security tool discovery (XSS/SQLi/SSRF/recon scanners, CVE PoCs), release tracking of your tool arsenal, target org monitoring (new repos, members, commits via snapshot diffing), code-search dorks for leaked secrets/endpoints, star/watch management, malware-PoC vetting. RUN at the START of every security research or bug bounty session. Use for continuous GitHub monitoring of a target org or of the security tooling ecosystem.
---

# KESTREL — tooling watch + target watch

The kestrel hovers, scans, then drops. This does the same to GitHub, on top of the authenticated `gh` CLI.

Two jobs:

1. **Tooling veille** — catch new scanners, PoCs and technique repos the day they appear. A new tool you test today beats the one everyone else finds next week.
2. **Target veille** — snapshot-diff the target's org. New public repo = fresh attack surface. New public member = new gists to read.

State lives in `${KESTREL_DIR:-~/.local/share/kestrel}/`. Every run diffs against the last one and only shows what's NEW. No diff, no noise.

Rate limits: core API 5000/h, search 30/min authenticated. Sleep 2s between search calls.

---

## PHASE 1 — Tooling veille (run at every session start)

```bash
/path/to/kestrel/scripts/toolwatch.sh
```

**Release tracking.** Watchlist at `$KESTREL_DIR/tools/tools-watchlist.txt`, one `owner/repo` per line, seeded with ~30 staples on first run (nuclei, subfinder, httpx, katana, ffuf, sqlmap, dalfox, ghauri, trufflehog, gitleaks, feroxbuster, jwt_tool...). The script stores the latest release/push per repo and prints a line only when it moved. Add whatever you actually use.

**Discovery.** Searches repos created since the last run for: `xss scanner`, `sqli`, `ssrf`, `bugbounty`, `recon`, `subdomain enumeration`, `cve poc`, `waf bypass`, `graphql security`, `jwt`, `deserialization`, `rce poc`, `lfi`, `ssti`, `cloud security`. Keeps repos with > 5 stars and a description, drops the noise regex (ctf/lab/homework/tutorial/writeup/interview...).

One catch: `gh search repos` silently ignores qualifiers inside the query string. The script uses `--created` and `--stars` flags. Do the same in manual searches.

**Trust heuristic.** New repos with PoCs are a known malware delivery vector aimed at researchers — fake CVE exploits carrying infostealers. For each candidate the script checks the author's account age (`gh api users/<owner>`). Under 180 days → the line is flagged `SUS:author-Nd-old` and the repo is NOT auto-starred.

That flag is a hint, not a verdict. Before running anything from `candidates.txt`:

- Read the code. PoCs are short, no excuse.
- `grep -riE 'curl|wget|requests\.(get|post)|urllib|socket|base64|eval|exec|subprocess'` — a "scanner" that beacons out isn't a scanner.
- Red flags: one giant blob file, obfuscated strings, binary release with no source, author account from last week with a single repo.
- If you run it anyway: container or VM, no tokens in env, no SSH keys, watch egress.

Triage survivors by README quality, PoC included, commit cadence, author history. Good ones go into the watchlist. A genuinely new capability (new bug class, new technique) means updating your playbooks the same day.

Manual spot checks:

```bash
# trending this week in bb tooling
gh search repos "bugbounty" --created=">$(date -u -d '7 days ago' +%F)" --stars=">20" \
  --json fullName,description,stargazersCount --jq '.[] | [.fullName, .stargazersCount, .description] | @tsv'

# latest release of one tool
gh api repos/projectdiscovery/nuclei/releases/latest --jq '[.tag_name, .published_at] | @tsv'
```

---

## PHASE 2 — Target org veille (snapshot diff)

```bash
/path/to/kestrel/scripts/orgwatch.sh <org> [state-name]
```

Snapshots the org's repos and public members into `$KESTREL_DIR/orgs/<name>/snapshots/`, diffs against the previous snapshot, writes NEW/DELETED items to `deltas/`. First run is the baseline.

On every following run:

- **New repo** → Phase 3 triage + Phase 4 dorks on it, same day. Fresh repos are the softest surface there is.
- **New member** → Phase 5 on their account.
- **Deleted repo** → check forks/network before assuming it's gone. Leaks survive in forks.

New commits on hot repos since last run:

```bash
SINCE="$(cat "$KESTREL_DIR/orgs/<name>/last-run.txt")"
gh api "repos/<org>/<repo>/commits?since=$SINCE&per_page=100" --paginate \
  --jq '.[] | [.sha[0:8], .commit.author.date, (.commit.message | split("\n")[0])] | @tsv'
```

---

## PHASE 3 — Repo triage (new target, one-shot)

```bash
ORG="target-org"
gh api "orgs/$ORG/repos?per_page=100" --paginate \
  --jq '.[] | [.full_name, .created_at, .pushed_at, .archived, .fork, .language] | @tsv' \
  | sort -t$'\t' -k3 -r
```

What to look at first: repos created in the last 30 days, recently pushed low-star internal tooling, archived repos whose code still runs in prod, forks with custom patches. Confirm the org is official before anything else (`gh api orgs/$ORG` → blog/email/verified domains). Typo-squats exist.

---

## PHASE 4 — Leak dorks (code search)

30 req/min on search. High-signal set first, replace `$DOMAIN` / `$TARGET`:

```bash
gh search code "\"$DOMAIN\" password" --limit 30 --json repository,path --jq '.[] | [.repository.nameWithOwner, .path] | @tsv'
gh search code "\"$DOMAIN\" api_key OR apikey OR secret" --limit 30 --json repository,path
gh search code "filename:.env $TARGET" --limit 30 --json repository,path
gh search code "extension:pem $TARGET" --limit 30 --json repository,path
gh search code "\"-----BEGIN RSA PRIVATE KEY-----\" $TARGET" --limit 30 --json repository,path
gh search code "\"api.$DOMAIN\" OR \"internal.$DOMAIN\" OR \"staging.$DOMAIN\"" --limit 30 --json repository,path
gh search code "filename:credentials $TARGET" --limit 30 --json repository,path
gh search code "\"$DOMAIN\" jdbc: OR mongodb:// OR postgres://" --limit 30 --json repository,path
gh search code "\"$DOMAIN\" hooks.slack.com" --limit 30 --json repository,path
```

Second pass: `filename:docker-compose.yml`, `filename:.npmrc _auth`, `filename:wp-config.php`, `language:yaml "$DOMAIN" token`.

On a hit: read the file (`gh api repos/{owner}/{repo}/contents/{path} -q .content | base64 -d`), confirm the asset belongs to the target, confirm the secret is LIVE. Dead creds are not a finding.

Code search indexes default branches only, files under 384KB, repos with activity. A dork that finds nothing proves nothing — if a confirmed org repo smells, clone it and run trufflehog/gitleaks over the full history.

---

## PHASE 5 — Members, personal repos, gists

```bash
gh api "orgs/$ORG/members?per_page=100" --paginate --jq '.[].login'

USER="jdoe"
gh api "users/$USER/repos?per_page=100" --paginate --jq '.[].full_name'
gh api "users/$USER/gists?per_page=100" --paginate --jq '.[] | [.html_url, .description] | @tsv'
gh search code "$DOMAIN user:$USER" --limit 20 --json repository,path
```

Employee gists and side projects leak internal hostnames, runbooks, Postman collections, dotfiles with tokens. Worth the time.

Issues and PRs tell you where the bugs were — fixed vulns are regression candidates, and you learn the internal URL structure for free:

```bash
gh search issues "org:$ORG security OR xss OR ssrf OR secret" --limit 30 --json repository,title,url
gh search prs "org:$ORG fix password OR token OR auth bypass" --limit 30 --json repository,title,url
```

---

## PHASE 6 — Star / watch

Not the same thing:

```bash
# STAR = bookmark (your shortlist)
gh api "user/starred/<owner>/<repo>" -X PUT

# WATCH = GitHub actually notifies you (releases, issues, PRs)
gh api "repos/<owner>/<repo>/subscription" -X PUT -f subscribed=true -f ignored=false
```

Watch 3-5 hot repos per target, max. More than that and notifications turn into a wall of noise you'll stop reading. Unwatch: `gh api repos/<owner>/<repo>/subscription -X DELETE`. Review your stars: `gh api user/starred --paginate --jq '.[].full_name'`.

---

## PHASE 7 — Alerts (optional)

Scripts print deltas to stdout and to `$KESTREL_DIR/**/deltas/`. Set `KESTREL_NOTIFY` to any command taking the delta path as `$1` — ntfy.sh, Discord webhook, whatever:

```bash
export KESTREL_NOTIFY='~/bin/notify.sh'
```

Cron for autonomous veille:

```cron
0 9 * * *    /path/to/kestrel/scripts/toolwatch.sh
0 */6 * * *  /path/to/kestrel/scripts/orgwatch.sh target-org
```

---

## REPORT FORMAT (keep it short)

```
TOOLS: 2 updates (nuclei v4.1.0, katana v1.3.0) | 3 candidates, 1 SUS (author 12d old — skipped)
TARGET acme-inc: NEW REPOS (1): acme-inc/api-gateway (created 2026-08-09) → triage + dorks launched
LEAKS: 2 unverified hits → verifying before report
ACTIONS: starred 4, watching acme-inc/api-gateway
```

---

## GOTCHAS

| API | Limit | Note |
|---|---|---|
| Core (`gh api`) | 5000/h | `--paginate` = 1 req per page |
| Search | 30/min | sleep 2s between dorks |
| `gh search repos` | query-string qualifiers ignored | use `--created`, `--stars`, `--language` flags |
| Code search | default branch, < 384KB, active repos | clone + trufflehog for history |

- Scope-check leaked assets before reporting. Vendor repos mentioning the target are usually out of scope.
- Skim `candidates.txt` once in a while and unstar junk. A starred list full of garbage is useless as a shortlist.
- Any `SUS` repo stays unstarred and unrun until you've read the code.
