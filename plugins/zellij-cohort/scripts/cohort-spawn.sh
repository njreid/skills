#!/usr/bin/env bash
# Open a new zellij tab running a fresh, autonomous `claude` session on one
# work package (Controller pattern — see .claude/skills/zellij-cohort).
#
#   scripts/cohort-spawn.sh <tab-name> <cwd> <prompt-file>
#
#     <tab-name>    zellij tab name (should name the work package, e.g. a slug
#                   or issue number — not "agent-1")
#     <cwd>         working directory for the new pane (the feature worktree)
#     <prompt-file> file containing the kickoff prompt, passed to `claude` as
#                   its initial message (argv, not shell — no escaping needed)
#
# Launches `claude --permission-mode auto "$(cat prompt-file)"` in the new
# tab. Prints the new tab's ID (zellij's own return value) on stdout.
set -euo pipefail

die() { echo "cohort-spawn: $*" >&2; exit 1; }

TAB="${1:-}"; CWD="${2:-}"; PROMPT_FILE="${3:-}"
[ -n "$TAB" ] && [ -n "$CWD" ] && [ -n "$PROMPT_FILE" ] \
  || die "usage: cohort-spawn.sh <tab-name> <cwd> <prompt-file>"
[ -d "$CWD" ] || die "cwd '$CWD' does not exist"
[ -f "$PROMPT_FILE" ] || die "prompt file '$PROMPT_FILE' does not exist"

PROMPT="$(cat "$PROMPT_FILE")"
[ -n "$PROMPT" ] || die "prompt file is empty"

zellij action new-tab --name "$TAB" --cwd "$CWD" -- \
  claude --permission-mode auto "$PROMPT"
