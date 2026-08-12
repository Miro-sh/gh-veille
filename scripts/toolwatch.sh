#!/usr/bin/env bash
# toolwatch.sh — track releases of known security tools + discover new ones on GitHub.
# Part of kestrel. State: ${KESTREL_DIR:-~/.local/share/kestrel}/tools/
set -uo pipefail

BASE="${KESTREL_DIR:-$HOME/.local/share/kestrel}/tools"
WATCHLIST="$BASE/tools-watchlist.txt"
STATE_DIR="$BASE/state"
CANDIDATES="$BASE/candidates.txt"
DELTA_DIR="$BASE/deltas"
mkdir -p "$STATE_DIR" "$DELTA_DIR"

TS="$(date -u +%F-%H%M)"
DELTA="$DELTA_DIR/tools-$TS.txt"
: > "$DELTA"

# --- seed watchlist on first run (edit freely: one owner/repo per line) ---
if [ ! -s "$WATCHLIST" ]; then
  cat > "$WATCHLIST" <<'EOF'
projectdiscovery/nuclei
projectdiscovery/subfinder
projectdiscovery/httpx
projectdiscovery/katana
projectdiscovery/naabu
projectdiscovery/dnsx
projectdiscovery/chaos-client
projectdiscovery/uncover
ffuf/ffuf
sqlmapproject/sqlmap
dalfox/dalfox
hahwul/XSStrike
commixproject/commix
trufflesecurity/trufflehog
gitleaks/gitleaks
tomnomnom/waybackurls
tomnomnom/gf
tomnomnom/httprobe
lc/gau
s0md3v/uro
s0md3v/Arjun
tomnomnom/meg
OWASP/Amass
epi052/feroxbuster
ghauri/ghauri
swisskyrepo/GraphQLmap
swisskyrepo/PayloadsAllTheThings
ticarpi/jwt_tool
mzet-/linux-exploit-suggester
GhostPack/Rubeus
EOF
fi

# --- 1. release tracking ---
echo "## NEW RELEASES / UPDATES" >> "$DELTA"
while read -r repo; do
  [ -z "$repo" ] && continue
  key="$(echo "$repo" | tr '/' '_')"
  state_file="$STATE_DIR/$key"

  rel="$(gh api "repos/$repo/releases/latest" --jq '[.tag_name, .published_at] | @tsv' 2>/dev/null || true)"
  if [ -z "$rel" ]; then
    rel="$(gh api "repos/$repo" --jq '["no-release", .pushed_at] | @tsv' 2>/dev/null || true)"
  fi
  [ -z "$rel" ] && continue

  prev="$(cat "$state_file" 2>/dev/null || echo '')"
  if [ "$rel" != "$prev" ] && [ -n "$prev" ]; then
    echo "UPDATED: $repo -> $rel (was: $prev)" | tee -a "$DELTA"
  fi
  echo "$rel" > "$state_file"
  sleep 0.3
done < "$WATCHLIST"

# --- 2. discovery of new tools ---
echo "" >> "$DELTA"
echo "## NEW TOOL CANDIDATES (since last run)" >> "$DELTA"
LAST_RUN="$(cat "$STATE_DIR/.last-discovery" 2>/dev/null || echo '')"
[ -z "$LAST_RUN" ] && LAST_RUN="$(date -u -d '7 days ago' +%F)"

KEYWORDS="xss scanner|sqli|ssrf|bugbounty|recon|subdomain enumeration|cve poc|waf bypass|graphql security|jwt|deserialization|rce poc|lfi|ssti|cloud security"
NOISE_RE='ctf|homework|internship|tutorial|course|writeup|cheat[ -]?sheet|\blab\b|\blabs\b|learning|interview|challenge|dvwa|benchmark|dissertation'
KNOWN="$BASE/known-tools.txt"
touch "$KNOWN"

IFS='|'
for kw in $KEYWORDS; do
  gh search repos "$kw" --created=">$LAST_RUN" --stars=">5" --limit 15 \
    --json fullName,description,stargazersCount,createdAt 2>/dev/null \
    --jq '.[] | [.fullName, .stargazersCount, .createdAt, (.description // "")] | @tsv' \
  | while IFS=$'\t' read -r full stars created desc; do
      [ -z "$desc" ] && continue
      echo "$full $desc" | grep -qiE "$NOISE_RE" && continue
      grep -qx "$full" "$KNOWN" && continue
      echo "$full" >> "$KNOWN"

      # trust heuristic: brand-new author accounts pushing "PoCs" are a
      # known malware delivery vector aimed at researchers
      owner="${full%%/*}"
      author_created="$(gh api "users/$owner" --jq '.created_at' 2>/dev/null || echo '')"
      sus=""
      if [ -n "$author_created" ]; then
        age_days=$(( ( $(date -u +%s) - $(date -u -d "$author_created" +%s) ) / 86400 ))
        [ "$age_days" -lt 180 ] && sus=" SUS:author-${age_days}d-old"
      fi

      echo "NEW: $full ($stars stars, $created) - $desc$sus" | tee -a "$DELTA"
      echo -e "$full\t$stars\t$created\t$desc$sus" >> "$CANDIDATES"

      # only auto-star repos that pass the trust heuristic — don't bookmark sus repos
      if [ -z "$sus" ]; then
        gh api "user/starred/$full" -X PUT >/dev/null 2>&1 || true
      fi
    done
  sleep 2
done
unset IFS

date -u +%F > "$STATE_DIR/.last-discovery"

# --- summary ---
if grep -qE '^(UPDATED|NEW):' "$DELTA"; then
  echo ""
  echo "=== DELTA: $DELTA ==="
else
  echo "no new tool activity since $LAST_RUN"
  rm -f "$DELTA"
fi

# --- optional notify hook: command receiving delta file path as $1 ---
if [ -n "${KESTREL_NOTIFY:-}" ] && [ -s "$DELTA" ] && grep -qE '^(UPDATED|NEW):' "$DELTA"; then
  $KESTREL_NOTIFY "$DELTA" >/dev/null 2>&1 || true
fi
