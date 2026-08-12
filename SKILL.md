---
name: gh-veille
description: GitHub veille for security research and bug bounty via gh CLI — new security tool discovery (XSS/SQLi/SSRF/recon scanners, CVE PoCs), release tracking of your tool arsenal, target org monitoring (new repos, members, commits via snapshot diffing), code-search dorks for leaked secrets/endpoints, star/watch management. RUN at the START of every security research or bug bounty session. Use for continuous GitHub monitoring of a target org or of the security tooling ecosystem.
---

# GITHUB VEILLE — security tooling + target monitoring

Continuous GitHub monitoring for security researchers, built on the authenticated `gh` CLI.

Two jobs:

1. **Tooling veille** — never miss a new scanner, PoC, or technique repo. New tool = test it on your current target before other researchers do.
2. **Target veille** — snapshot-diff a target org: new public repo = fresh attack surface, new member = new accounts to mine.

State lives in `${GH_VEILLE_DIR:-~/.local/share/gh-veille}/`. Snapshots enable diffing — only report what is NEW.

Rate limits: core API 5000/h, search API 30/min authenticated. Sleep 2s between search calls.

---

## PHASE 1 — Tooling veille (run every session start)

```bash
/path/to/gh-veille/scripts/gh-toolwatch.sh
```

**Release tracking** — watchlist at `$GH_VEILLE_DIR/tools/tools-watchlist.txt` (one `owner/repo` per line, seeded with ~30 staples on first run: nuclei, subfinder, httpx, katana, ffuf, sqlmap, dalfox, ghauri, trufflehog, gitleaks, feroxbuster, jwt_tool...). The script compares latest release/push per repo against local state and prints only NEW versions. Add any tool you rely on to the watchlist.

**Discovery** — searches repos created since the last run for: `xss scanner`, `sqli`, `ssrf`, `bugbounty`, `recon`, `subdomain enumeration`, `cve poc`, `waf bypass`, `graphql security`, `jwt`, `deserialization`, `rce poc`, `lfi`, `ssti`, `cloud security`. Filters: > 5 stars, non-empty description, noise regex (ctf/lab/homework/tutorial/writeup/interview...). Survivors are printed, auto-starred, and appended to `candidates.txt`.

IMPORTANT: use `--created` / `--stars` flags with `gh search repos`. Qualifiers written inside the query string are silently ignored.

Triage a candidate by: README quality, PoC included, commit cadence, author history. Good ones move into the watchlist. When a genuinely new capability appears (new bug class covered, new technique), update your own playbooks the same day.

Manual spot checks:

```bash
# Trending this week in bug bounty tooling
gh search repos "bugbounty" --created=">$(date -u -d '7 days ago' +%F)" --stars=">20" \
  --json fullName,description,stargazersCount --jq '.[] | [.fullName, .stargazersCount, .description] | @tsv'

# Latest release of a specific tool
gh api repos/projectdiscovery/nuclei/releases/latest --jq '[.tag_name, .published_at] | @tsv'
```

---

## PHASE 2 — Target org veille (snapshot diff)

```bash
/path/to/gh-veille/scripts/gh-veille.sh <org> [state-name]
```

Snapshots the org's repo list and public members into `$GH_VEILLE_DIR/orgs/<name>/snapshots/`, diffs against the previous snapshot, prints only NEW/DELETED items to `deltas/`. First run = baseline. Then, at every session start on this target:

- **New repo** → run Phase 3 triage + Phase 4 dorks on it immediately. Fresh repos are the softest attack surface.
- **New member** → mine their personal repos and gists (Phase 5).
- **Deleted repo** → check forks/network before it vanishes; leaks survive in forks.

Also capture new commits on hot repos since last run:

```bash
SINCE="$(cat "$GH_VEILLE_DIR/orgs/<name>/last-run.txt")"
gh api "repos/<org>/<repo>/commits?since=$SINCE&per_page=100" --paginate \
  --jq '.[] | [.sha[0:8], .commit.author.date, (.commit.message | split("\n")[0])] | @tsv'
```

---

## PHASE 3 — Repo triage (one-shot, new target)

```bash
ORG="target-org"
gh api "orgs/$ORG/repos?per_page=100" --paginate \
  --jq '.[] | [.full_name, .created_at, .pushed_at, .archived, .fork, .language] | @tsv' \
  | sort -t$'\t' -k3 -r
```

Priorities: newly created repos (< 30d), recently pushed low-star internal tooling, archived repos whose code is still deployed, forks with custom patches. Validate the org is official first (`gh api orgs/$ORG` → blog/email/verified domains) — beware typo-squats.

---

## PHASE 4 — Leak dorks (code search)

Search API = 30 req/min. High-signal set, replace `$DOMAIN` / `$TARGET`:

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

Any hit → read the file (`gh api repos/{owner}/{repo}/contents/{path} -q .content | base64 -d`), confirm the asset belongs to the target (scope check), confirm the secret is LIVE before reporting. Dead creds = not a finding.

Code search indexes only default branches and files < 384KB. On a confirmed org repo with near-misses, clone and run trufflehog/gitleaks over full git history — index misses what history keeps.

---

## PHASE 5 — Members, personal repos, gists

```bash
gh api "orgs/$ORG/members?per_page=100" --paginate --jq '.[].login'

USER="jdoe"
gh api "users/$USER/repos?per_page=100" --paginate --jq '.[].full_name'
gh api "users/$USER/gists?per_page=100" --paginate --jq '.[] | [.html_url, .description] | @tsv'
gh search code "$DOMAIN user:$USER" --limit 20 --json repository,path
```

Employee gists and side repos leak internal hostnames, runbooks, Postman collections, dotfiles with tokens.

Issues/PRs mining (reveals fixed vulns → regression candidates, internal URL structure):

```bash
gh search issues "org:$ORG security OR xss OR ssrf OR secret" --limit 30 --json repository,title,url
gh search prs "org:$ORG fix password OR token OR auth bypass" --limit 30 --json repository,title,url
```

---

## PHASE 6 — Star / watch

Two distinct mechanisms, use both deliberately:

```bash
# STAR = personal bookmark (your recon shortlist / tooling collection)
gh api "user/starred/<owner>/<repo>" -X PUT

# WATCH = GitHub pushes you notifications on releases/issues/PRs — free native veille
gh api "repos/<owner>/<repo>/subscription" -X PUT -f subscribed=true -f ignored=false
```

Watch only the 3-5 hottest repos per target (main app, infra, mobile) or notification noise will bury the signal. Unwatch: `gh api repos/<owner>/<repo>/subscription -X DELETE`. Review starred list: `gh api user/starred --paginate --jq '.[].full_name'`.

---

## PHASE 7 — Alerts (optional)

The scripts print deltas to stdout and to `$GH_VEILLE_DIR/**/deltas/`. To get push alerts, set `GH_VEILLE_NOTIFY` to any command that reads the delta file path as `$1` — e.g. a webhook curl, ntfy.sh, Discord, Slack:

```bash
export GH_VEILLE_NOTIFY='~/bin/notify.sh'   # receives delta file path as $1
```

Cron for autonomous veille:

```cron
0 9 * * *  /path/to/gh-veille/scripts/gh-toolwatch.sh
0 */6 * * * /path/to/gh-veille/scripts/gh-veille.sh target-org
```

---

## REPORT FORMAT (concise)

```
TOOLS: 2 updates (nuclei v4.1.0, katana v1.3.0) | 3 candidates (owner/repo — one-line verdict each)
TARGET acme-inc: NEW REPOS (1): acme-inc/api-gateway (created 2026-08-09) → Phase 3+4 launched
LEAKS: 2 unverified hits → verifying before report
ACTIONS: starred 4, watching acme-inc/api-gateway
```

---

## GOTCHAS

| API | Limit | Note |
|---|---|---|
| Core (`gh api`) | 5000/h | `--paginate` = 1 req per page |
| Search | 30/min | sleep 2s between dorks |
| `gh search repos` | qualifiers in query string ignored | use `--created`, `--stars`, `--language` flags |
| Code search | default branch, < 384KB, active repos only | clone + trufflehog for history |

- Always scope-check leaked assets before reporting: vendor repos mentioning the target are usually out of scope.
- Star hygiene: the discovery filter is not perfect — unstar junk candidates during triage so your starred list stays a useful shortlist.
