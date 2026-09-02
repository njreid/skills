# The CloneManager role — running a machine pool for a cohort

Companion to `SKILL.md`. Read this when a fan-out is large enough that keeping
the test machines healthy is a job of its own.

Written from a 2026-09-01 fan-out: ~13 packages, a pool that went 5 → 10 → 3
instances, five distinct ways a machine died, and roughly a dozen checks that
returned a confident wrong answer. Every rule below cost something.

---

## 1. When to split the role

One session cannot both merge PRs and keep a pool alive. Above roughly **six
concurrent packages**, split:

| | Controller | CloneManager |
|---|---|---|
| Owns | scope, review, merge, the tab board | machines, disk, allocation, prep |
| Never | manages instances | merges, reviews, implements, runs `git` writes |

The split works because the Controller's queue is *human-paced* (review, judge,
merge) while the pool's is *event-paced* (a box fills, a gate dies, a package
frees a machine). Interleaving them means whichever is louder starves the other.

**The CloneManager is not a subordinate.** Its job includes refusing the
Controller's instructions when the machine state contradicts them — which
happened repeatedly and correctly. Give it that authority explicitly or it will
defer and you will lose the value.

---

## 2. Derive the pool; never maintain a list

**The single highest-value change of the whole exercise.** Do not keep a list of
machine ids in a config file. Query the cloud provider for a tag:

```sh
POOL="${POOL:-$(aws ec2 describe-instances \
  --filters Name=tag:Name,Values=<pool-tag> Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].InstanceId' --output text)}"
```

A hand-maintained list was the largest single failure class observed —
`UNI_CLONE_POOL is unset` hit 9 of 22 sessions, 35 times — because the file was
gitignored and per-worktree, so every pool change needed copying to N worktrees
and any gate run in the gap got a stale or terminated id.

Three non-obvious consequences:

- **Put the derivation in the committed script, not the config file.** Then it
  propagates by version control. But note it therefore arrives *late* — a branch
  gets it only when it merges. Plan a transition where both work.
- **A derivation that silently returns a SHORT list is more dangerous than one
  that fails loudly.** One machine carried a legacy tag and vanished from the
  pool while actively running someone's job. Diff both directions against an
  expected set before trusting it; count matching is not enough.
- **Transient states fall outside an enumerated filter, in both directions.**
  A shutting-down instance still reports `running` for up to a minute, so a
  derivation can hand out a dying machine. And a machine mid-stop reports
  neither `running` nor `stopped`, so a filter listing both **loses it from your
  inventory** — which reads as "a machine disappeared" rather than "my query has
  a gap". Both happened in one session, in opposite directions.

  So enumerate what you want only when you *act*; when you **count**, exclude
  what is gone instead:

  ```sh
  # inventory: robust, no transient can fall through
  --query 'Reservations[].Instances[?State.Name!=`terminated`].InstanceId'
  # NOT: Name=instance-state-name,Values=running,stopped
  ```

  A filter built from the states you expect quietly omits the ones you did not
  think of, and the missing row looks like missing hardware.

## 3. Allocation: the tag is the holder, and "untagged" is not "idle"

Allocation by tag (`Feature=<slug>` present = held) is sound. The trap is
inferring **activity** from it:

> **Releasing a machine clears a tag. It does not stop the work running on it.**

An untagged machine was found running a 48-minute build whose owner had finished
and released. A `/tmp` sweep there would have destroyed two live build
sandboxes. This happened **three times** in one session, twice with the
coordinator asserting the box was free.

**Always verify at the moment of action**, never from a survey or a report:

```sh
n=$(pgrep -c -f "[r]ustc|[c]argo" 2>/dev/null); [ -z "$n" ] && n=0
```

- `pgrep -c` **exits 1 on zero matches**, so `|| echo 0` prints `0` *twice* and
  your guard reads `"0 0" != "0"` and aborts on an idle box. Capture, then default.
- Run idle checks through a **direct remote command, not a wrapper**. A wrapper
  that passes your payload as `bash -lc '<text>'` puts the pattern in a command
  line that `pgrep -f` then matches — **the check counts itself** and reports
  2–3 on an idle machine.
- The bracket trick (`[r]ustc`) prevents self-match, **but only if the
  unbracketed literal appears nowhere else in the same command**. Comparing both
  forms in one command makes the bracketed one match the other's text.
- **List, don't count, when the answer is surprising.** A count cannot show you
  that it is counting itself.

Also cross-check periodically: **every holder tag against the live worktree
list.** A tag whose worktree no longer exists is capacity nobody is coming back
for.

And: **a package's machine need is a function of its CURRENT scope, not its
kickoff.** A "design-only, needs no machine" package can be promoted to
implementation mid-flight. When a holder looks wrong, ask the coordinator — they
are the one who changes scope.

## 4. Triage: three ways a machine goes unreachable

They look alike from a distance and need opposite fixes. **The discriminator is
whether the machine appears in the remote-agent inventory at all.**

| Symptom | Cause | Fix |
|---|---|---|
| **Appears, agent Online, but every command fails instantly** — ~2ms elapsed, empty stdout *and* empty stderr, even `echo hi` | Root disk 100% full; the agent cannot stage its script | **Terminate and replace.** Growing the volume and rebooting does *not* work — cloud-init dies on ENOSPC writing its own status file before it reaches the resize |
| **Never appears; commands sit Pending forever**; console shows `dial tcp …:443: i/o timeout` | No network egress to the control-plane endpoint | Relaunch with the networking the endpoint needs |
| **Healthy in every API; a *test* fails with "No space left on device"** | `/tmp` (small tmpfs) exhausted while root is fine | Sweep `/tmp` — see §5 |

The third is the nastiest because every dashboard says the machine is fine, and
the failure surfaces inside someone's test run as though it were their bug.

## 5. Disk: judge headroom against the workload about to run

The rule that cost a machine: **a static percentage cannot express headroom.**
A box with 32G free is fine for a docs package and doomed for a full test suite.
The one machine left un-resized — cleared as "not at the alarm threshold" — was
then handed exactly the workload that filled it, and bricked mid-run.

Corollary: **the machine you skip should be the one with headroom, not the one
about to run the heaviest job.**

Two filesystems, two regimes:

- **Root**: size it for the heaviest job plus the image's own baggage. Measure
  rather than guess — a full workspace build was 59–88G, so 120G roots bricked
  twice in an afternoon and 250–300G retired the failure mode entirely.
- **`/tmp`**: usually a *fixed* small tmpfs, and it does not grow with root.
  Measure the per-run cost (here: **~2.2G per completed run** against a 16G
  tmpfs ≈ 7 runs from empty) and express thresholds in **runs of headroom**:
  alert below 3, act below 2. A 92%-full alarm on a 16G tmpfs leaves 1.3G —
  already inside one run's appetite, so it fires too late to help.

### The leak scales with runs, not runtime — and it inverts your intuition

Sandbox directories leak on **successful** runs too, not only killed ones —
~2.2G each. So the rate tracks **number of runs**, not elapsed time and not
failures.

That flips which machine deserves watching. The dangerous one is **not** the box
eighty minutes into a single long job; it is the box re-running a twelve-minute
targeted test over and over. Measured: a long-gate machine accumulated ~2.2G in
99 minutes, while an *iterating* lane — spec, small change, targeted test,
repeat — went **51% → 96% in about an hour**, roughly 7G, and was minutes from
failing when it was caught mid-build.

So: **watch sandbox-directory count, not elapsed time, and sweep on count.**
A machine hosting a spec-and-iterate package needs checking several times an
hour; one grinding a single full suite needs checking once. Anyone sizing by
"how long has this been running" will watch the wrong box.

**And sweep unconditionally before handing over a long job**, whatever the count
says. This matters most under a "defer the full gate to the end" policy: the
iterating phase runs for hours accumulating debris, and the long run arrives
*far* from where the debris was created. A machine can sit at five runs' worth
of residue all afternoon and then be asked for a 99-minute job. A sweep costs
seconds; a job dying at minute 80 on ENOSPC costs the whole run and reads as a
code failure.

Note that deferring gates also **raises peak concurrency while lowering total
usage** — instead of runs trickling through, every lane converges on the pool at
once. Size for the convergence, not the average.

**Sweep at handover** — on release and before hand-out — and the cadence
question disappears for the common case. Keep a headroom watch for machines held
across many sequential runs, since those never hit a handover.

Sweep order: descending sandbox-directory count. That count *is* the
accumulated-run measure; no separate bookkeeping needed.

## 6. Destructive sweeps: decide, assert, then destroy

A sweep that deletes as it walks **will** one day delete the thing its skip
branch was meant to protect, and you will not be able to tell from the output.
Observed: a skip branch that silently failed to fire, whose own counters
disagreed with its own listing.

**Never interleave "decide" and "destroy".**

```
build KEEP set  →  build DELETE set  →  assert disjoint,
                                        assert every referenced item ∈ KEEP
                                        (abort, deleting nothing, if either fails)
                                     →  delete only the precomputed list
                                     →  assert every KEEP item still exists
```

Two independent protections, so neither has to be perfect:

1. **Not referenced by any live process** — build the referenced set from
   `/proc/<pid>/cmdline` **and** `cwd` **and** every `fd/*` symlink, so a
   process that merely holds a descriptor is caught.
2. **Untouched for 30+ minutes** — a live sandbox is recent by definition.

Then the closing assertion. Deleting 50 of 52 things looks identical whether the
2 survivors were protected or simply missed; only a positive check distinguishes
them. This caught a real failure the same day it was written.

Note that a process holding a sandbox may itself be **orphaned debris** — check
`ppid == 1`. Leaked daemons are their own class: they survive their sandbox
being deleted and hold memory indefinitely. And `ps -p <pid>` **succeeds for a
zombie**, so "still alive" from that check means nothing; look at `STAT` for `Z`
and kill the *parent*.

## 7. Standing up a machine

**Stage under a separate tag; retag into the pool only after every check
passes. This is the default, not an option.**

Launch with `Name=<pool-tag>-prep`, prepare, verify, *then* `Name=<pool-tag>`.
Confirm the derivation still returns its old count during prep, and confirm the
staging tag has **zero leftovers** afterwards — an un-retagged box is capacity
nobody can see.

The race this closes is not obvious: tagging at launch makes a machine
assignable while its package install is still running, and the failure then
surfaces to a lane as an inexplicable mid-run error rather than as "this machine
is not ready". The lane investigates its own code. Staging converts a confusing
distributed failure into a local, visible one.

**Verify functionally, not by presence.** Two checks worth copying exactly:

- Not `command -v node` but *launch the browser and capture a real screenshot*.
  "Installed" and "can produce a screenshot" are different claims, and the
  visual harness needs the second.
- Not `rustc --version` alone but *confirm the version comes from the pin file*
  (`rustup show` naming the override). A default toolchain that happens to match
  the pin is indistinguishable from a working override until the day they
  diverge — and then every machine breaks at once.

Bake into the image what every run needs; do per-machine prep only for what
cannot be baked. Prep is not done until a **positive functional check** passes —
`command -v node` proves nothing; launching the browser and capturing a real
screenshot proves the whole path.

Re-baking an image pays for itself fast: removing stale checkouts reclaimed 42G
*per machine* and eliminated a recurring manual chore.

**Never bake a credential you cannot justify.** Inventory before imaging
(cloud-CLI caches, host credentials, shell history, agent transcripts). If a
credential is genuinely needed at runtime, inject it at first boot from a secret
store and have the boot script **fail loudly** when it cannot — a machine that
boots fine and fails every job later on auth is much worse than one that refuses
to come up. Report what you find to a human by *name and path*, never by value,
and let them decide.

## 8. Sizing: throughput is usually the constraint, not count

With a ~99-minute job, adding machines does not shorten anything. Count only
binds when packages actually **wait**. Make "something waited, here is the slug
and the duration" the trigger for growing the pool — not a free-machine
threshold. Otherwise you buy idle capacity to solve a latency problem.

Watch the instance family too: burstable instances are priced for mostly-idle
workloads, which is the inverse of a build farm pinned at 100% CPU. But do not
switch on price alone — measure **end-to-end wall-clock** on one machine first,
with identical cache state on both sides (cold both, or the comparison is
meaningless), and pre-commit what each outcome means before running it.
