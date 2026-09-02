#!/usr/bin/env bash
# One-shot fan-out status board: every zellij tab running a cohort `claude`
# session, cross-referenced with its worktree's branch, ahead/behind vs
# origin/main, and any PR for that branch. Read-only.
#
#   scripts/cohort-status.sh
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"

echo "=== zellij tabs ==="
zellij action list-panes --tab --json 2>/dev/null | python3 -c '
import json, sys
panes = json.load(sys.stdin)
for p in panes:
    if p.get("is_plugin"):
        continue
    cols = [p.get("tab_id"), p.get("tab_name"), p.get("id"), p.get("pane_cwd", ""), p.get("pane_command", "")]
    print("\t".join(str(c) for c in cols))
' | column -t -s $'\t'

echo
echo "=== worktrees / branches / PRs ==="
git -C "$REPO_ROOT" worktree list | while read -r wt_line; do
  dir="$(awk '{print $1}' <<<"$wt_line")"
  branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
  [ "$branch" = "main" ] && continue
  ahead_behind="$(git -C "$dir" rev-list --left-right --count "origin/main...$branch" 2>/dev/null || echo '?	?')"
  pr="$(gh pr list --head "$branch" --state all --limit 1 --json number,state,title \
        --jq 'if .[0] then "#\(.[0].number) \(.[0].state)" else empty end' 2>/dev/null)"
  [ -z "$pr" ] && pr="(no PR)"
  printf '%-45s %-40s behind/ahead=%s  %s\n' "$dir" "$branch" "$ahead_behind" "$pr"
done
