#!/usr/bin/env bash
# Run a command in the repo on a pool clone, over SSM, without the three
# footguns that have each bitten us repeatedly (see CLAUDE.md → "EC2 clone-out").
#
#   scripts/clone-exec.sh <instance-id> <command...>
#
# e.g. scripts/clone-exec.sh i-0abc... 'git rev-parse HEAD'
#      scripts/clone-exec.sh i-0abc... 'df -h /'
#
# WHEN TO USE THIS WRAPPER, AND WHEN NOT TO. There is no single "always" rule
# here, and reaching for one breaks the check that guards destructive work:
#
#   REPO COMMANDS  -> ALWAYS this wrapper. It injects the `cd`, proves the pwd,
#                     and propagates the payload's exit code. A hand-rolled SSM
#                     payload that happens to work is indistinguishable from one
#                     that ran in $HOME.
#   PROCESS TABLE  -> NEVER this wrapper. Use direct `aws ssm send-command`.
#                     The payload travels as `bash -lc '<text>'`, so `pgrep -f`
#                     matches the wrapper itself and reports 2-3 on an idle box.
#                     SSM writes its payload to a script file, so the pattern
#                     never appears in a cmdline. See the CAUTION below.
#
# The failure is asymmetric, which is why the split matters: a repo command run
# without the wrapper reads as a clean tree from the wrong directory, and a
# process check run WITH it reads as busy when the box is idle. One says "safe
# to publish", the other says "do not delete" — and both are wrong in the
# direction that costs you.
#
# What it enforces, and why each one exists:
#
#  1. `sudo -u`, never `sudo -iu`. `-i` runs the TARGET USER'S LOGIN SHELL, which
#     on these clones is fish — so the `bash -lc <payload>` you think you are
#     running is first tokenized by fish, and any `$(...)` in the payload dies
#     with `fish: Expected a variable name after this $.` `sudo -u njr bash -lc`
#     runs bash directly, and `-l` still sources the login profile, so the
#     toolchain resolves exactly the same (verified: rustc 1.97.1 either way).
#
#  2. The `cd` is injected here, not left to the caller. `sudo -[i]u njr` starts
#     in njr's HOME, not the repo. A caller who forgets ends up running in $HOME,
#     where `git status --porcelain | wc -l` cheerfully returns 0 — indis-
#     tinguishable from a clean tree. That exact false negative nearly got a bad
#     AMI published; the footgun was hit 5+ times in one task while documented.
#
#  3. Positive evidence, always. Every run prints the resolved pwd and a trailing
#     RC=<n>, so a check can never pass by returning nothing. A verification that
#     looks identical on success and on "I was not where I thought" is not a
#     check.
#
# CAUTION — A PROCESS CHECK RUN THROUGH THIS WRAPPER COUNTS ITSELF. The payload
# travels as the argument to `bash -lc '<command text>'`, so the command text is
# visible in that process's own cmdline. `pgrep -f "rustc|cargo"` therefore
# matches the wrapper and reports 2-3 on a completely idle box. Direct
# `aws ssm send-command` does NOT have this problem: SSM writes the payload to a
# script file, so the pattern never appears in any cmdline.
#
# The bracketed form `[r]ustc|[c]argo` fixes it — but ONLY when used alone. Put
# the bracketed and unbracketed forms in one command to compare them and the
# bracketed regex matches the unbracketed literal sitting in the same cmdline,
# and both read the same wrong number. That second-order trap cost a real
# diagnosis on 2026-09-01.
#
# So: run idle/liveness checks through DIRECT SSM, not this wrapper. And when a
# count is surprising, LIST instead (`pgrep -a`) — a count cannot show you that
# it is counting itself.
#
# CAUTION — `nohup` ALONE DOES NOT DETACH A LONG RUN LAUNCHED THROUGH HERE. The
# payload runs inside an SSM session; if the launcher is killed, the session is
# torn down and takes the whole process tree with it despite nohup. The log then
# simply stops mid-compile with no verdict — which is INDISTINGUISHABLE from the
# 24KB tail truncation callers are told not to read as failure. Use `setsid`,
# which puts the run in its own session:
#
#     setsid nohup bash -lc '<cmd>' </dev/null >/dev/null 2>&1 & disown
#
# Getting this wrong once cost two gate runs, and — because the caller's poller
# then reported the surviving run as dead — a SECOND `just gate` was launched on
# top of a live one, so two runs contended for cargo's exclusive build lock on
# one clone.
#
# But do NOT over-generalise that to "backgrounding kills the work". Two cases
# look identical from the launcher and mean opposite things:
#
#   PAYLOAD INSIDE an SSM session (this wrapper, or any `bash -lc` you send):
#     dies with the session when the launcher is killed. Needs `setsid`.
#     Recovery: relaunch it — nothing is running.
#
#   LOCAL LAUNCHER that DISPATCHES an SSM command (`feature-clone.sh gate`,
#     `pool-gate.sh`): the real work is a server-side SSM command, and the local
#     process is only a poller. Killing it is harmless; the gate keeps running.
#     Recovery: find the command id and poll `get-command-invocation` — do NOT
#     relaunch, or you get two gates contending for cargo's build lock, which is
#     the same collision from the opposite direction.
#
# So before relaunching anything, establish which of the two you killed.
#
# Parameters go to SSM as real JSON via a temp file: the --parameters SHORTHAND
# does not interpret JSON escapes, so a multi-line script collapses (issue #129).
set -euo pipefail

die() { echo "clone-exec: $*" >&2; exit 1; }

IID="${1:-}"; shift || true
CMD="${*:-}"
[ -n "$IID" ] && [ -n "$CMD" ] || die "usage: clone-exec.sh <instance-id> <command...>"

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
[ -f "${SELF_DIR}/feature-clone.env" ] && . "${SELF_DIR}/feature-clone.env"
: "${UNI_CLONE_REPO:=/home/njr/code/univrs}"
: "${UNI_CLONE_USER:=njr}"
: "${AWS_PROFILE:=admin}"
: "${AWS_REGION:=us-west-2}"
: "${CLONE_EXEC_TIMEOUT:=600}"

command -v aws >/dev/null 2>&1 || die "aws CLI not found"
aws() { command aws --profile "$AWS_PROFILE" --region "$AWS_REGION" "$@"; }

aws sts get-caller-identity >/dev/null 2>&1 || die \
  "AWS credentials unusable for profile '${AWS_PROFILE}' (expired SSO?). Run: aws sso login --profile ${AWS_PROFILE}"

case "$CMD" in
  *' -iu '*|*'sudo -i'*)
    die "refusing: the payload contains 'sudo -i', which routes through fish and mangles \$(...).
     This wrapper already runs as ${UNI_CLONE_USER} via 'sudo -u ... bash -lc'; drop the sudo." ;;
esac

# Single line, &&-joined. The pwd echo is the positive evidence; RC is printed
# unconditionally so a caller can distinguish "command failed" from "no output".
INNER="cd '${UNI_CLONE_REPO}' && echo \"PWD=\$(pwd)\" && { ${CMD}; }"
REMOTE="sudo -u ${UNI_CLONE_USER} bash -lc $(printf '%q' "$INNER"); echo \"RC=\$?\""

# `executionTimeout` (a DOCUMENT parameter, default 3600, max 172800) is what
# bounds how long the command may RUN. `--timeout-seconds` only bounds how long
# SSM waits for it to START. Pass both, from the same budget, so a long command
# is not silently capped at an hour.
PARAMS="$(mktemp)"; trap 'rm -f "$PARAMS"' EXIT
printf '%s' "$REMOTE" \
  | CET="$CLONE_EXEC_TIMEOUT" python3 -c 'import json,os,sys; print(json.dumps({"commands":[sys.stdin.read()],"executionTimeout":[os.environ["CET"]]}))' \
  > "$PARAMS"

CID="$(aws ssm send-command \
  --instance-ids "$IID" \
  --document-name AWS-RunShellScript \
  --parameters "file://${PARAMS}" \
  --timeout-seconds 3600 \
  --query 'Command.CommandId' --output text)" \
  || die "send-command failed for ${IID}"

# Poll. An instance whose root is 100% full accepts the command and fails it in
# milliseconds with empty stdout AND stderr; one with no egress never registers
# and sits Pending forever. Both are called out explicitly rather than left to
# look like a generic error — see CLAUDE.md's triage discriminator.
for _ in $(seq 1 "$((CLONE_EXEC_TIMEOUT / 5))"); do
  sleep 5
  STATUS="$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" \
    --query 'Status' --output text 2>/dev/null || echo Pending)"
  case "$STATUS" in Success|Failed|Cancelled|TimedOut) break ;; esac
done

OUT="$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" \
  --query 'StandardOutputContent' --output text 2>/dev/null || true)"
ERR="$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" \
  --query 'StandardErrorContent' --output text 2>/dev/null || true)"
ELAPSED="$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$IID" \
  --query 'ExecutionElapsedTime' --output text 2>/dev/null || true)"

[ -n "$OUT" ] && printf '%s\n' "$OUT"
[ -n "$ERR" ] && printf '%s\n' "$ERR" >&2

if [ "$STATUS" != "Success" ]; then
  if [ -z "$OUT" ] && [ -z "$ERR" ]; then
    case "$STATUS" in
      Pending)
        die "${IID}: still Pending — the SSM agent never picked this up. Usually NO EGRESS:
     a clone launched without a public IP cannot reach the SSM endpoint. Check
     'aws ssm describe-instance-information' — if the instance is absent, that is it." ;;
      *)
        die "${IID}: ${STATUS} in ${ELAPSED} with EMPTY stdout and stderr. That signature is a
     100%-FULL ROOT DISK — the agent cannot stage its script. Terminate and replace;
     growing the volume and rebooting does NOT recover it (cloud-init dies on ENOSPC
     before growpart runs)." ;;
    esac
  fi
  die "${IID}: command ${STATUS}"
fi

case "$OUT" in
  *"PWD=${UNI_CLONE_REPO}"*) ;;
  *) die "${IID}: never reached ${UNI_CLONE_REPO} — output has no matching PWD line.
     Treat any result above as meaningless." ;;
esac

# PROPAGATE THE INNER COMMAND'S EXIT CODE. SSM's own Status is Success whenever
# the outer script ran, which it does even when the payload fails — so the only
# truthful signal is the RC= line the payload prints, and until this was wired
# up the wrapper printed `RC=1` and exited 0.
#
# That made the idiomatic wait loop silently wrong:
#     until scripts/clone-exec.sh "$IID" 'grep -q DONE /log'; do sleep 60; done
# exited on its FIRST iteration and reported success, telling three separate
# callers their gate had finished when it had not. Exactly the "a check that
# looks identical on success and on failure" trap this script's own header warns
# about — in the script itself.
INNER_RC="$(printf '%s\n' "$OUT" | sed -n 's/^RC=\([0-9]\{1,\}\)$/\1/p' | tail -1)"
case "$INNER_RC" in
  '') die "${IID}: no RC= line in the output — cannot tell whether the command succeeded." ;;
  0)  ;;
  *)  exit "$INNER_RC" ;;
esac
