#!/usr/bin/env bash
# Send a message to another cohort tab's running `claude` session without
# switching focus to it (Controller pattern — see .claude/skills/zellij-cohort).
#
#   scripts/cohort-msg.sh <pane-id> <message-file>
#
# Always dumps the pane first so the caller can eyeball what that session is
# currently doing before interrupting it (a message sent mid-tool-call can
# land wrong) — read the printed dump before trusting the send happened at a
# sane moment. `write-chars` does not submit on its own; this always follows
# up with an explicit Enter.
set -euo pipefail

die() { echo "cohort-msg: $*" >&2; exit 1; }

PANE="${1:-}"; MSG_FILE="${2:-}"
[ -n "$PANE" ] && [ -n "$MSG_FILE" ] || die "usage: cohort-msg.sh <pane-id> <message-file>"
[ -f "$MSG_FILE" ] || die "message file '$MSG_FILE' does not exist"

MSG="$(cat "$MSG_FILE")"
[ -n "$MSG" ] || die "message file is empty"

echo "--- current state of pane $PANE (review before sending) ---"
zellij action dump-screen --pane-id "$PANE" 2>&1 | tail -30
echo "--- sending ---"

zellij action write-chars --pane-id "$PANE" "$MSG"
zellij action send-keys --pane-id "$PANE" Enter
