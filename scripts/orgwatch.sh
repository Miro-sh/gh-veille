#!/usr/bin/env bash
# orgwatch.sh <org> [state-name] — snapshot a GitHub org (repos + public members),
# diff against the previous snapshot, print only NEW/DELETED items.
# Part of kestrel. State: ${KESTREL_DIR:-~/.local/share/kestrel}/orgs/<name>/
set -uo pipefail

ORG="${1:?usage: orgwatch.sh <org> [state-name]}"
NAME="${2:-$ORG}"
BASE="${KESTREL_DIR:-$HOME/.local/share/kestrel}/orgs/$NAME"
SNAP_DIR="$BASE/snapshots"
DELTA_DIR="$BASE/deltas"
mkdir -p "$SNAP_DIR" "$DELTA_DIR"

TS="$(date -u +%F-%H%M)"
NOW_SNAP="$SNAP_DIR/snap-$TS"
mkdir -p "$NOW_SNAP"

# --- current state ---
gh api "orgs/$ORG/repos?per_page=100" --paginate \
  --jq '.[] | [.full_name, .created_at, .pushed_at] | @tsv' 2>/dev/null \
  | sort > "$NOW_SNAP/repos.tsv"

gh api "orgs/$ORG/members?per_page=100" --paginate --jq '.[].login' 2>/dev/null \
  | sort > "$NOW_SNAP/members.txt"

# --- diff vs previous snapshot ---
PREV="$(ls -1d "$SNAP_DIR"/snap-* 2>/dev/null | grep -v "$NOW_SNAP" | sort | tail -1)"
DELTA="$DELTA_DIR/delta-$TS.txt"
: > "$DELTA"

if [ -z "$PREV" ]; then
  echo "FIRST RUN — baseline snapshot saved, no diff." | tee -a "$DELTA"
  echo "repos: $(wc -l < "$NOW_SNAP/repos.tsv") | members: $(wc -l < "$NOW_SNAP/members.txt")" | tee -a "$DELTA"
else
  NEW_REPOS="$(comm -13 <(cut -f1 "$PREV/repos.tsv" | sort) <(cut -f1 "$NOW_SNAP/repos.tsv" | sort) || true)"
  DEL_REPOS="$(comm -23 <(cut -f1 "$PREV/repos.tsv" | sort) <(cut -f1 "$NOW_SNAP/repos.tsv" | sort) || true)"
  NEW_MEMBERS="$(comm -13 "$PREV/members.txt" "$NOW_SNAP/members.txt" || true)"
  DEL_MEMBERS="$(comm -23 "$PREV/members.txt" "$NOW_SNAP/members.txt" || true)"

  {
    echo "# delta $ORG @ $TS (vs $(basename "$PREV"))"
    [ -n "$NEW_REPOS" ]   && printf '\n## NEW REPOS\n%s\n' "$NEW_REPOS"
    [ -n "$DEL_REPOS" ]   && printf '\n## DELETED REPOS\n%s\n' "$DEL_REPOS"
    [ -n "$NEW_MEMBERS" ] && printf '\n## NEW MEMBERS\n%s\n' "$NEW_MEMBERS"
    [ -n "$DEL_MEMBERS" ] && printf '\n## REMOVED MEMBERS\n%s\n' "$DEL_MEMBERS"
    if [ -z "$NEW_REPOS$DEL_REPOS$NEW_MEMBERS$DEL_MEMBERS" ]; then
      echo "no changes"
      rm -f "$DELTA"
    fi
  } | tee /dev/stderr
fi

date -u +%FT%TZ > "$BASE/last-run.txt"

# --- optional notify hook: command receiving delta file path as $1 ---
if [ -n "${KESTREL_NOTIFY:-}" ] && [ -s "$DELTA" ]; then
  $KESTREL_NOTIFY "$DELTA" >/dev/null 2>&1 || true
fi
