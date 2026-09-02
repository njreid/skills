---
name: zellij-cohort
description: >-
  Use when running or coordinating a multi-agent fan-out — spawning one zellij
  tab per work package, each an autonomous `claude` session in its own
  worktree, then reconciling their output back into main. Covers the Controller
  role (spawn, message without stealing focus, status board, retire a tab,
  merge) and the CloneManager role that splits off above ~6 packages (deriving
  a machine pool from cloud tags, allocation hygiene, triaging an unreachable
  box, disk and /tmp policy, safe destructive sweeps, standing up and sizing
  the pool), plus the verification discipline that keeps both honest. Triggers:
  "fan out to new agents", "spawn a tab for this work package", "message the
  other tab", "check on the cohort", "Controller session", "CloneManager",
  "one agent per worktree", "clone pool", "gate on a pool box", "a box is
  unreachable", "clone ran out of disk", "reconcile the cohort's work".
---

# zellij-cohort: the Controller pattern

> **Where the scripts live.** This plugin bundles the three zellij mechanics
> (`cohort-spawn.sh`, `cohort-msg.sh`, `cohort-status.sh`) and a remote-exec
> wrapper (`clone-exec.sh`) under `${CLAUDE_PLUGIN_ROOT}/scripts/`. Paths below
> are written as `scripts/<name>` because they originated in a repo that keeps
> them at the repo root — use whichever exists:
>
> ```sh
> "${CLAUDE_PLUGIN_ROOT}/scripts/cohort-msg.sh" <pane-id> <message-file>
> ```
>
> The three cohort scripts are repo-agnostic and work anywhere zellij is
> running. `clone-exec.sh` runs a command in a repo on a remote machine over
> AWS SSM; it expects `UNI_CLONE_REPO` to point at the repo path **on that
> machine** (default `/home/njr/code/univrs` — override it), and assumes the
> remote user is `njr` unless `UNI_CLONE_USER` says otherwise. The pool
> commands it references (`feature-clone.sh`, `pool-gate.sh`) are project
> specific and are **not** bundled: supply your own, or read
> `references/clonemanager.md` for what they need to do.


For running several independent, autonomous `claude` sessions side by side in
this repo — one zellij tab per work package — with a single Controller
session (you) that monitors and merges. See `CLAUDE.md` → "Controller
workflow" for when this pattern applies and the git/EC2-pool rules around it;
this skill is the operational how-to for the zellij mechanics.

## Two roles, once the fan-out is big enough

Above roughly **six concurrent packages**, split the coordinator in two. One
session cannot both merge PRs and keep a machine pool alive: review is
human-paced, while the pool is event-paced (a box fills, a gate dies, a package
frees a machine), and whichever is louder starves the other.

| | **Controller** | **CloneManager** |
|---|---|---|
| Owns | scope, review, merge, the tab board | machines, disk, allocation, prep |
| Never | manages instances | merges, reviews, implements, runs `git` writes |

Give the CloneManager **explicit authority to refuse** — its job includes
telling the Controller "that box is not idle, I am not touching it". That
refusal saved a live gate more than once in the fan-out this skill is written
from; a deferential pool manager is worth much less than an argumentative one.

Two references carry the detail:

- **`references/clonemanager.md`** — pool derivation from tags, allocation
  hygiene, the machine-unreachable triage matrix, disk policy, safe sweeps,
  standing up a machine, sizing.
- **`references/verification-discipline.md`** — the twelve ways a check
  returned a confident wrong answer in one session, and the six habits that
  catch them. Read before writing any check something destructive depends on.

## Reconciling the work

Fanning out is the easy half. Three things bite on the way back in:

- **A branch's green gate proves the branch, not the trunk.** Two independently
  correct PRs, each green, touching different lines, merged cleanly — and the
  combination did not compile. Run the full workspace build **on main after
  merging**, especially after any merge that adds a field to a widely
  constructed type. Make "widely constructed" measurable:
  `git grep -l 'TypeName {' -- '*.rs' | wc -l` — 12 sites is a warn-the-lanes
  situation, 81 is a stop-the-line one. Take the count at merge time on the
  merge result; it grew 71 → 81 in one evening.
- **Before re-gating a branch because the trunk moved, ask whether the delta
  moves anything the existing evidence asserted.** A ~99-minute gate is worth a
  minute of thought. But the cheap version of this question is a trap, so use
  the narrow form:

  > Not *"is the change in the built artefact?"* — that is too coarse and will
  > be wrong. Ask: **does this delta move any quantity the passing evidence
  > actually asserted?**

  Two real examples, and the second is why the coarse version fails:

  - A comment-only change to a shell script. Not compiled, no test reads it.
    Inert on any reading.
  - A modification to a documentation file. "Docs are inert" sounds safe and is
    **false here** — the web binary embeds the docs tree and serves it, the
    build prints an embedded-file count, and there are tests over it. What made
    *this* change inert was narrower: it modified a file **already present** at
    the gate base, so the embedded *count* was unchanged, and the only consumers
    were a count-minimum assertion and an extension-keyed fallback. Extra lines
    inside an already-embedded file move neither. **Adding** a doc file would
    have moved the count; adding a new **extension** would have hit the
    fallback test.

  So the question is one level deeper than "does the build touch this": it is
  "what did the green run actually claim, and can this delta change it?" You
  cannot answer that without knowing what the relevant tests assert — and if you
  cannot establish that, re-gate.

  **The failure mode is the valuable half.** An inertness argument that is too
  coarse buys you a re-gate skip that is silently wrong: *the gate you did not
  run cannot tell you it would have failed.* So pair it with a backstop that
  does not depend on the reasoning being right — **run the full workspace check
  on the merge result regardless.** Inertness saves the 99-minute gate, never
  the workspace check.

  Note this and the blast-radius count are the same question from opposite
  ends: blast-radius asks *"how many places could this break?"* before merging;
  inertness asks *"could this break anything?"* before re-gating.

- **Tooling fixes do not reach a lane until its branch merges main.** These
  scripts run from the *caller's* checkout, so "it's fixed on main" is not
  "you have the fix". Verify with
  `git merge-base --is-ancestor <fix> HEAD`, not by grepping for a string the
  fix happens to contain.

  **That check is reliable in one direction only.** *"Is fix X in my branch?"*
  is an ancestry question and ancestry answers it. *"Is my branch merged into
  main?"* looks like the same question and is not: under a **squash merge** your
  commits are not ancestors of main **by design**, so `--is-ancestor` reports
  "not merged" for work that landed cleanly. Check the *content* instead — are
  the files you touched byte-identical on main? Same tool, adjacent question,
  opposite reliability.
- **A lane's scope can change mid-flight.** "Its kickoff said design-only" goes
  stale exactly the way "its tag is absent" does. The Controller is the only
  one who knows current scope — route holder questions there rather than
  concluding a machine is idle.

## The three operations

### 1. Spawn a tab for a work package
```
scripts/cohort-spawn.sh <tab-name> <worktree-dir> <prompt-file>
```
- `<tab-name>` should name the work package (a slug or `#<issue>`), never
  "agent-1" — the tab list is the at-a-glance fan-out board.
- `<worktree-dir>` is that package's feature worktree (already claimed via
  `scripts/new-feature.sh` if it's a fresh issue).
- `<prompt-file>` holds the kickoff message as a real file — write it with
  Write/Edit first, don't inline a long prompt as a shell argument. Put it
  under the scratchpad, not the repo.

This launches `claude --permission-mode auto "$(cat prompt-file)"` in the new
tab, in that directory, as a genuinely fresh session — it has none of the
Controller's conversation context, so the prompt must be self-contained: the
issue number, the branch/worktree it's already sitting in (or needs to claim),
which skill to follow (`feature-workflow` for anything shippable), the EC2
pool rule (heavy tests via `scripts/feature-clone.sh <slug> gate`, never on
this host), and that it should open a PR and stop — not merge to main itself.

### 2. Message a tab without switching focus
```
scripts/cohort-msg.sh <pane-id> <message-file>
```

> **PANE ids, never TAB ids — and they diverge permanently.** `cohort-msg.sh`,
> `dump-screen` and `write-chars` all take a **pane** id; `list-tabs` prints
> **tab** ids. They coincide only until the first finished tab is closed, and
> never again after that. `zellij action list-panes` is the only authority —
> its `✳ <title>` names the agent, so you can map it without guessing.
>
> This fails **silently and dangerously**: a tab id is usually a valid pane id
> too, so the send "succeeds" and lands on the wrong agent, while a message to
> a pane that no longer exists is simply lost. Both happened in the 2026-09-01
> fan-out — two agents received substantial instructions meant for someone
> else, and a hold on a security PR vanished, so its author sat waiting for a
> review that had already been sent into the void. Worse, the collisions are
> not random: with 13 tabs open, tab 18 was one agent while pane 18 was
> another, so the *same number* addressed two different sessions depending on
> which namespace you were in.
>
> Re-derive the map from `list-panes` whenever you have closed or spawned a
> tab, and keep tab ids for `go-to-tab` and nothing else.

This always dumps the pane's current screen before sending — **read that dump**
before trusting the send lands at a sane moment; a message shoved in
mid-tool-call can land wrong. `write-chars` alone does not submit; the script
always follows with an explicit Enter.

### 3. Check the whole cohort at a glance
```
scripts/cohort-status.sh
```
Prints every zellij tab/pane (name, cwd, running command) next to its
worktree's branch, ahead/behind vs `origin/main`, and any PR for that branch
(state included — a `MERGED` or `CLOSED` PR on a still-open worktree is your
cue to clean it up: `cargo clean` the `target/`, `git worktree remove`,
delete the branch, `scripts/feature-clone.sh <slug> release`).

### 4. Retire a tab once its package is merged

A tab whose PR is merged is finished — its session has been told to stand down
and is burning a slot on the board. Close it or give it new work; don't leave it
parked. Do this as part of the merge, not as a later sweep: stale tabs make
`list-tabs` stop matching reality, which is what the board is for.

```
zellij action close-tab-by-id <id>          # targeted — does NOT steal focus
```
Use `close-tab-by-id`, never `close-tab`/`close-pane` (those act on whatever is
focused, i.e. usually the Controller itself). Then retire the worktree per
`feature-workflow` stage 8: `git worktree remove <path>`, `git branch -D <branch>`
(squash-merged branches don't look merged to `-d`), and
`scripts/feature-clone.sh <slug> release` if it still holds a clone.

**Close or repurpose?** Repurpose — `zellij action rename-tab-by-id <id> <slug>`
and kick off the next package in the existing pane — when there is unclaimed
backlog *and* a free clone for it. Close when the pool is saturated: a package
with no clone to gate on just re-creates the contention you are trying to drain.
Check `scripts/feature-clone.sh <any> status` before deciding. Note a repurposed
tab's session still carries the old package's context, so it needs a full,
self-contained kickoff for the new one — or `/clear` first; a fresh tab is often
cleaner than reusing a long-running session.

Confirm the session is genuinely done before closing (see the last rule below) —
merged PR *and* an idle pane, not one or the other.

## Rules

- **One work package = one tab.** Don't put two features' work in one pane —
  same collision-proofing reason `feature-workflow` gives one worktree per
  slug.
- **A merged package's tab gets closed or repurposed in the same pass as the
  merge.** The tab list is the board; a finished tab left open makes it lie.
- **Tab names are the board.** Rename with
  `zellij action rename-tab-by-id <id> <name>` if a tab's purpose changes;
  don't leave stale names once a package's scope shifts.
- **The Controller never runs a pool-agent's git for it.** Read its diff via
  `git -C <worktree> diff`/`log` before merging; a tab session's own claim
  that its tests pass is not evidence — the pasted `feature-clone.sh gate`
  output in its PR is.
- **`--permission-mode auto`** is the standard launch mode for a cohort tab —
  it runs unattended without per-tool prompts. Don't upgrade a tab to
  `bypassPermissions` without the user's explicit say-so; that's a materially
  bigger blast radius (this repo's Bash auto-classifier already blocks some
  destructive AWS/git patterns even under `auto` — a cohort session hitting
  one of those should stop and surface it, exactly as the Controller does).
- Before closing/reusing a tab, confirm its session actually finished (PR
  opened, or explicitly blocked) via `cohort-status.sh` or a dump-screen —
  don't assume a quiet pane means done.
- **Brief with the check, not the conclusion.** "The box is free", "all four
  have the fix", "it picks the fix up automatically", "it's seconds of CPU, not
  a compile" — four confident briefings in one session, all wrong, each because
  the speaker asserted a mechanism they had not verified. Two were caught only
  because the receiving agent checked instead of complying. *"I believe it's
  free — confirm with `pgrep` before you act"* costs one line and survives being
  wrong.
- **A snapshot is not a property.** "32G free", "untagged", "ENOSPC is real
  now", "there are six free boxes" — all true when observed and false minutes
  later. Phrase durable rules as checks (*"check `df /tmp` before believing an
  ENOSPC"*), and rebuild any list of machines from live state **at the moment
  of action**, never from a survey. A terminate list captured at survey time
  would have killed a box that had been re-tagged in the interim.
- **Judge headroom against the workload about to run**, not against a static
  threshold. A machine with 32G free is fine for a docs package and doomed for
  a full test suite — and the one box skipped as "not at the alarm threshold"
  was then handed exactly the job that filled it. Corollary: the machine you
  skip should be the one with headroom, not the one about to run the heaviest
  job.
