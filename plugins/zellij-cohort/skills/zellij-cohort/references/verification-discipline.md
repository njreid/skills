# Verification discipline for multi-agent fan-outs

Companion to `SKILL.md`. Read this before trusting a check, and before writing
one that something destructive depends on.

A single fan-out produced the table below: every row a check that returned a
plausible value while measuring something other than the intended thing. Not
carelessness — the coordinator, the pool manager and the package agents
contributed roughly equally, so this is a property of the work rather than of
who is doing it.

(The table grew several times during that one session, which is why nothing here
commits to a count: a number in prose goes stale the next time someone adds a
row, and a stale count in a document about stale claims is a poor advertisement.)

---

## The one rule

> **Never accept a proxy for the thing you care about when the thing itself is
> one command away.**

Every instance below is that rule violated. The proxy was always cheaper to
read, always correlated with the truth, and always wrong at the moment it
mattered.

| The proxy | What it was taken to mean | What it actually meant |
|---|---|---|
| `Feature` tag absent | machine is idle | a tag was cleared; work may still be running |
| `ps -p <pid>` succeeds | process is alive | it may be a zombie |
| `pgrep -c … \|\| echo 0` | process count | prints `"0 0"` on zero — every guard using it aborts |
| `git status --porcelain \| wc -l` = 0 | clean tree | you were not in a repo |
| parameter exists | parameter is usable | it held a 14-char placeholder |
| `growpart` exits 0 | filesystem grew | only the partition grew |
| SSM `Status: Success` | the command succeeded | the *outer* script ran |
| wrapper exits 0 | inner command succeeded | exit code was never propagated |
| `df` below the alarm | safe | safe *for now*, not for the job about to run |
| a number in the left column | the produced value | the assert was `(expected, actual)` |
| tab id | that agent | the same integer is a different agent as a pane id |
| "it's on main" | you have the fix | scripts run from *your* checkout |
| a field present in a **list** API | the same field from the **get** API | the list projection returns `None`; only `get` populates it |

## Seven habits that catch these

### 1. Positive evidence, never absence
A check whose success and failure both produce empty output, or both produce
`0`, is not a check. Make it print something only a real success could produce:
the resolved working directory, the commit sha, the actual `df` line, an
`OK` marker your code emits after the thing worked.

> `DIRTY_COUNT=0` meant "clean tree" *and* "not in a repo". Adding a `pwd` to
> the same output distinguished them and prevented publishing a bad machine image.

**Applied to a pipeline: confirm each stage RAN, don't infer it from absent
errors.** "No lint errors" is byte-identical whether the linter passed or never
executed — a skipped stage and a clean stage produce the same silence. One lane
reported its gate as six counted stage markers alongside the results:

```
FMT=1 CHECK=1 CLIPPY=1 TEST=1 KDLCHECK=1 KDLPERMITS=2
SUITES=150 PASSED=3252 FAILED=0 ERRORLINES=0 PANICS=0
```

Every claim there is something that had to *happen*, not something that failed to
appear. `ERRORLINES=0` alone would have been satisfied by a gate that fell over
before the first stage.

**Demonstrated on a live, unfinished run** — which is better evidence than any
retrospective, because the numbers were true at the moment they were read:

```
FMT=1 CHECK=1 CLIPPY=1 KDLCHECK=0 KDLPERMITS=0
SUITES=121 PASSED=2755 FAILED=0 FAILEDLINES=0
```

Read the counts alone: 2,755 passed, zero failures, zero failure lines. Clean,
healthy, entirely believable. **It is not a pass — it is a gate that has not
finished**, and the only token in that output which says so is `KDLCHECK=0`.

That is the whole point of a stage marker: it distinguishes *"has not run yet"*
from *"ran clean"* in precisely the case where every failure-shaped signal is
**legitimately** zero. Had that lane's driver died at that instant and had it
fetched only counts, it would have held a fully self-consistent set of numbers
describing a pass that never happened.

So state completeness as a positive assertion: **a finished run has every stage
marker ≥ 1.** Not "no complaints" — "all the things that had to happen, happened".

**A stage marker is a BOOLEAN DRESSED AS A COUNT. Assert `≥ 1` and attribute no
meaning to the magnitude.** Note `KDLPERMITS=2` in the example above: two readers
of the same log reported 2 and 1, because one counted `grep -c "kdl-permits"` —
occurrences of the *string*, which appears in both the recipe echo and the
`kdl-permits: OK` output line — and the other matched the echo alone. So the
field named for stage executions was counting pattern occurrences.

It is harmless for the `≥ 1` rule, **and that is exactly why it would have
survived indefinitely: it is only wrong in a dimension nobody was reading.** A
count of pattern occurrences is a *proxy* for a count of stage executions,
shipped as though it were the thing — the same substitution this document exists
to catch, committed inside a field invented an hour earlier to catch it. If you
find yourself reasoning about *why* a marker reads 2, you are reading a number
that was never designed to carry that.

**But the patterns are wrapper-specific, and a wrong pattern is indistinguishable
from a missing stage.** Two wrappers in one repo produced two log formats: one
emitted `===FMT===` style markers, the other redirected the build tool's raw
output where the boundaries are its own *command echoes* (`cargo fmt --all
--check`, `cargo clippy … -D warnings`). Greps written for the first, run against
the second, returned `FMT=0 CHECK=0 CLIPPY=0 TEST=0` — reported against a run
that had already exited 0.

That is a **false incompleteness claim**, and it looks exactly like the true
positive the rule exists to produce. Acting on it would have meant telling a lane
to re-run a 101-minute job that had passed.

So the rule needs a guard of its own: **before trusting a zero, confirm your
pattern matches at least one line somewhere.** A count of zero means either "the
stage did not run" or "I cannot see this stage" — and only the second is your
fault. Once again the disagreement is the signal: an exit code of 0 next to four
zeroed stages cannot both be right, and the cheaper thing to doubt is the
instrument you just wrote.

### 2. Make it fail on purpose, once
Before depending on a check, break it deliberately and watch it fail. Thirty
seconds. This was the only entry in that table caught *before* it cost anything
rather than after.

```sh
wrapper <target> 'exit 42'   # must exit 42
wrapper <target> 'true'      # must exit 0
until wrapper <target> 'grep -q NEVER /dev/null'; do echo waiting; break; done
```

**Why this matters more than the catalogue suggests.** Look again at the table
above: almost every entry is a check that fired when it should not have, or
returned a value that was visibly odd. That is not because over-firing is the
common failure — it is because **over-firing is the only failure you can notice
without looking.** A guard that is wrong in the quiet direction — fires slightly
late, or not at all, or passes something it should have caught — never
announces itself. It produces exactly the output you expected, which is why it
survives review.

So the catalogue is not a census of what goes wrong; it is a census of what goes
wrong *loudly*. The quiet half is unmeasured and probably larger. Deliberately
breaking a check is the only way to sample it, because it converts a silent
failure mode into an observable one on your schedule rather than on production's.

Two live consequences worth internalising:

- A rule you have just fixed in one place may be encoded in several. **Grep for
  the rule, not the symptom.** In one session a threshold was corrected in one
  watcher, left stale in a second, and found a third time on a branch that had
  not fired yet — which would later have looked like a fresh bug rather than an
  unfixed one, and been debugged twice.

  **But do this in the right order, because a mechanical sweep propagates
  whatever you give it.** In that same session the three copies were fixed,
  verified by grep, and the replacement rule was *still wrong* — a subtler
  proxy that the sweep then installed consistently everywhere. Two more copies
  had to be corrected an hour later.

  > Grep answers **"how many places encode this rule?"** It is no tool at all
  > for **"is the rule right?"** — and a bad rule swept consistently is *harder*
  > to see than a bad rule in one place, because consistency reads as
  > correctness.

  So: **ask whether the new rule is the thing you care about or a proxy for it,
  and only then propagate.** The worked example is instructive precisely because
  the proxy is so plausible — a free-machine count standing in for "a request
  cannot be served". That holds until there are no more requests, at which point
  zero free machines means *fully utilised*, the best state a pool can be in.
  No amount of grepping surfaces that. Only asking what the number is *for*.
- That grep answers the tractable half of "correct when written, never re-read
  against a later rule". The other half — *an invariant going stale silently
  while nobody is looking* — has no cheap check, and it is honest to say so
  rather than to imply the first half covers it.

### 3. Emit labelled fields; parse by label, never by position

Make this the default shape of every remote or cross-process read, before you
know of any reason to:

```sh
# remote
echo "CPU=$c LINES=$l PROCS=$n"
# local
grep -oE 'CPU=[0-9]+' | cut -d= -f2
```

It is offered here as a **default, not a caution**, deliberately. The
justification — that a wrapper's own `PWD=`/`RC=` trailer makes "the last number
at end of line" its exit code rather than your value — is real and is written up
later in this document. But a caution has to be *recalled at the moment of
writing*, and the moment of writing is exactly when you are absorbed in choosing
the right signal. The lane that hit this had just replaced a structurally wrong
monitor and was pleased with its new reasoning: **all the care went into picking
the signal and none into reading it.**

A habit is a rule you no longer have to remember, which is why it survives being
tired. Three people avoided this hazard by habit without knowing it existed; the
one who reasoned about it carefully is the one it caught.

### 4. Output for facts, exit codes for decisions
Read output when you want a *number*; check exit status when you want a
*branch*. And never let a wait loop hinge on an exit code you have not
personally watched fail — a loop over a wrapper that always returned 0 exited on
its first iteration and reported success, causing a second job to be launched on
top of a live one.

### 5. A snapshot is not a property
"32G free" was true when measured and false an hour later, under the workload
the machine was then given. Same shape as "untagged means idle" and "ENOSPC is
now always real". When you state a condition, ask whether you are describing a
**reading** or an **invariant**, and phrase the durable version:

> not *"ENOSPC is now a real bug"* but *"check `df /tmp` before believing an
> ENOSPC"* — the first is false the moment a disk fills again.

### 6. Check the version, not the usage
Auditing "did I rely on the broken behaviour?" gives a reassuring answer even
when you are running the broken version. Check what you are *running*:

```sh
git merge-base --is-ancestor <fix-commit> HEAD   # authoritative for THIS question
grep -c <marker> <script>                        # only if you know a marker
```

Grepping for a string the fix happens to contain silently skips any fix you
lack a marker for. Ancestry does not.

**But ancestry answers one direction only.** *"Is fix X in my branch?"* — yes,
authoritative. *"Is my branch merged into the trunk?"* — no, and it looks like
the same question. Under a **squash merge** your commits are not ancestors of
the trunk **by design**, so the check reports "not merged" for work that landed
cleanly. Verify by *content* instead: are the files you touched identical on the
trunk? Same tool, adjacent question, opposite reliability — and this caveat was
itself added to one file and left out of another for an hour, which is the
grep-for-the-rule lesson applied to the document that states it.

### 7. Say "lower bound" when it is one
A scan that stops at the first error, a count that misses feature-gated code, a
sample of three — say so. Three people did this unprompted in one session and
all three were right to: each of their numbers was later found incomplete, and
the caveat is what stopped it being treated as proof.

## Two structural patterns

### Decide, assert, then destroy
Never interleave choosing and deleting. Build the keep set and the delete set,
assert they are disjoint and that everything protected is in the keep set,
**abort having destroyed nothing** if not, then delete only the precomputed
list, then assert the survivors survived. A skip branch that fails to fire is
invisible in a delete-as-you-go loop.

### Establish which half you killed
Long-running remote work has two shapes that fail identically and recover
oppositely:

- **Payload inside a remote session** — dies with the session. Needs
  `setsid nohup … </dev/null >/dev/null 2>&1 & disown`. Recovery: **relaunch**,
  nothing is running.
- **Local launcher that dispatched remote work** — is only a poller. The work is
  server-side and survives. Recovery: **find the job id**; relaunching gives you
  two jobs contending for the same lock.

Both halves were hit for real, from opposite directions — one agent relaunched
because a broken poller said a live job was dead; another nearly abandoned a
live job after killing a harmless launcher. The rule is not "always detach", it
is **establish which of the two you killed before relaunching**.

## Grade your own guards honestly, or they decay into decoration

A guard that refuses to proceed spends credibility every time it fires. That
budget is only replenished by the aborts that were *real*. So how you record an
abort matters as much as the abort:

> **A false alarm banked as a save is worse than no record at all.** It inflates
> the guard's apparent value while destroying the only signal that could tell
> you whether it is earning its abort rate.

The failure is slow and it looks like success the whole way down:

1. The guard aborts on an edge case it does not understand.
2. You record it as "the guard caught something" — it did stop, after all.
3. Repeat. The abort rate climbs; the recorded save rate climbs with it.
4. Nobody can now distinguish a real catch from the noise, because both are
   filed identically.
5. People start routing around it — a flag, a retry, an allowlist entry.
6. The first genuine catch is indistinguishable from the noise you trained
   everyone to expect, and it is ignored.

By step six the guard is worse than absent: absent, someone would have checked
manually; present-and-discredited, they trust a check that no longer works.

**So grade every abort into three buckets, out loud, in the report:**

- **SAVE** — it prevented a real loss. Say what would have been lost.
- **FALSE ALARM** — it blocked something safe. Say why, and fix the guard.
- **UNKNOWN** — you could not tell. This is the honest third option and the one
  most often collapsed into "save"; resist that.

Worked example from the session this skill comes from: a sweep guard aborted
rather than deleting 50 directories, four of which were listed as
process-referenced. Tempting to bank as a save — the guard did abort, loudly,
printing its sets. But the four paths were *already deleted* and merely held
open by a dying process, so the deletion it blocked was entirely safe. **False
alarm, not a save.** Grading it that way is what produced the fix (restrict the
referenced set to paths that still exist) instead of a warm feeling.

This applies to every guard, not just destructive ones — a lint allowlist, a
known-flake list, a citation checker, a disk threshold. Each one is a claim that
its firing means something. **The claim is only true while its false positives
are counted against it.**

Corollary worth stating separately: *a guard that has never fired is untested,
not trustworthy.* Break it on purpose once (see habit 2) so its first real firing
is not also its first firing.

That corollary has unusually strong evidence behind it. In the session this
skill comes from, **four independent lanes arrived at it separately**, none
having read the others' work — one reintroduced the config divergence its new
test was meant to detect; one ran two opposite mutations and showed the suite
failed *differently* under each; two mutation-tested the drift guards they had
just written. Every one of them had switched the question from **"did this
pass?"** to **"can this fail?"**

Those are different questions and only the second tells you anything. A passing
test proves the code and the test agree; it does not prove the test can
disagree. Convergence by four people who could not have copied each other is
about as good as evidence for a practice gets.

## Correct-but-partial is invisible; absence is not

The single most transferable idea here, and it unifies two domains that look
unrelated.

**Observability.** A control-plane `list` call returns
`{Status: "Success", ResponseCode: null}`. The per-item `get` returns
`{Status: "Success", ResponseCode: 0}`. A table built from the list does not
look broken — it looks like *a successful run with no error code*, with the word
`Success` sitting next to the null **corroborating** it. A column of bare nulls
would invite suspicion. `Success` plus null invites a shrug.

**Testing.** A test that asserts only "non-empty" keeps passing when the thing it
guards changes meaning, because the surviving assertion is **still true**. It is
not a broken test; it is a true test of something you stopped caring about.

Same mechanism in both:

> The failure is not that information is missing. It is that **the information
> that remains is correct**, and therefore reassuring. Absence is detectable.
> Correct-but-partial is not.

This is why "look more carefully" fails as a remedy. There is nothing wrong to
see: every value present is accurate, every field is populated as designed, and
the reader's instinct to trust corroboration is working exactly as it should.
The reassurance is *produced by* the surviving truth.

**The fix is the same in both domains: a second constraint that must move in the
opposite direction.**

- For the verdict: read `{Status, ResponseCode}` as a pair from `get`, and treat
  a null code as a *fourth state* (alongside pass, fail, and the in-flight
  sentinel) rather than as "no errors".
- For the test: assert something that would have to *change* if the behaviour
  changed — a count, an exact value, an ordering — not merely that output exists.

The general form: **pair every reassuring signal with one that fails loudly when
the first goes stale.** A single signal cannot distinguish "healthy" from
"still true but no longer about the thing you meant".

Related traps in the same family, all of which look fine in isolation:

- An identifier abbreviated for **human reading** used for **machine lookup**. A
  hand-completed UUID is *syntactically valid*, so nothing downstream objects;
  the only signal is a result that disagrees with someone else's measurement.
  Publish full identifiers, and resolve a prefix rather than completing it.

  **Two independent axes decide whether an abbreviation is safe, and the obvious
  command often checks neither.** The tidy rule — "abbreviate where the tool
  resolves prefixes" — is half right and was measured wrong before it reached
  this page:

  | | **Ambiguity**: does a too-short prefix fail loudly? | **Existence**: does it actually look the object up? |
  |---|---|---|
  | `git rev-parse --verify <prefix>` | **yes** — `fatal: Needed a single revision` | **NO** — a fabricated 40-hex string is echoed back, exit 0 |
  | `git rev-parse --verify <id>^{commit}` | yes | yes — exit 128 |
  | `git cat-file -e <id>` | yes | yes — exit 1 (verified against a real id as control) |
  | control-plane `get-<item>` | n/a, exact match only | yes — errors on a missing id |
  | control-plane `list` + filter | n/a | **quietly no** — returns an *empty set*, exit 0 |

  So git is safe on ambiguity and **unsafe on existence under its most obvious
  command**, which is precisely the failure that bit a real lane. An
  abbreviation is safe for lookup only when **both** hold.

  **And the echo is worse than the missing check.** `rev-parse --verify` does not
  merely decline to look the object up — it *prints the fabricated value back*
  and exits 0. So any script shaped `SHA=$(git rev-parse --verify "$x")` receives
  a syntactically perfect identifier for an object that does not exist, with no
  diagnostic, and carries it downstream **as provenance**. A missing check leaves
  you where you started; an echo launders an invention into something
  indistinguishable from a resolved value. Read it as a **parser, not an
  existence check** — reach for `^{commit}` or `cat-file -e` when the object
  has to be real.

  And note the corollary that catches the fix itself: *"resolve the prefix
  instead of completing it"* is right, but the resolve command's failure mode is
  an **empty result set, not an error** — the same shrug shape as
  `Success`-with-a-null-code. **Expect exactly one row, and treat zero as
  unresolved rather than as absent.**
- A table whose **selection predicate** changed without the header saying so.
  Filtering by recency makes a row mean "current state"; filtering by identity
  makes it mean "this actor's whole history" — so a historical failure becomes
  expected content rather than an alarm. Same values, different semantics.
  **Label the predicate in the table**, not in the prose around it: prose does
  not travel with a pasted table.

## A fix can introduce a hazard in a different dimension

A remote-exec wrapper was hardened to print positive evidence — the resolved
working directory first, the inner exit code last:

```
PWD=/repo
<your output>
RC=0
```

Both lines are the point. They are why the wrapper is trustworthy, and why it
was recommended to everyone. **They are also contaminants for any consumer that
parses by position.** Measured, same command, two parsers:

```
echo 42       | grep -oE '[0-9]+$' | tail -1   ->  0    # the wrapper's RC
echo CPU=42   | grep -oE 'CPU=[0-9]+'          ->  42
```

"The last number at end of line" is now *always* the wrapper's exit code. A
monitor doing exactly that read `CPU=0` on every poll and declared a healthy
two-hour job wedged — and its alert reasoned confidently from a number that was
never its own.

**Fix: label every field and parse by label, never by position.** Emit
`CPU=… LINES=… PROCS=…` and match on the label. That survives the trailer, line
reordering, and any diagnostic the wrapper adds later.

The general lesson is not about wrappers:

> Adding a diagnostic line to shared tooling **changes an output contract**.
> Positional consumers break, silently, and none of them was wrong when it was
> written.

So a hardening change needs the same care as a behaviour change: ask who parses
this, and whether they parse by position. Note also that the one place that
survived here did so *by luck of an anchor* — a `^[0-9]+$` pattern that the
`RC=0` line cannot match. Luck is not a review outcome.

And two details worth copying from how it was caught:

- **The second derivation is what exposed the instrument.** "CPU static at zero"
  contradicted "driver alive and log growing", and the disagreement is what
  prompted checking the *measurement* rather than the machine. A single-signal
  monitor would have been internally consistent and wrong.
- **Give unparseable output its own branch.** In that monitor, "cannot read the
  machine" and "the machine is fine" were the same case — absence-as-evidence,
  living inside the thing meant to detect trouble.

## When being wrong destroys the evidence

Rank your wrong answers by what the *natural next action* does, not by how wrong
they are. Some errors are self-correcting; others delete the thing that would
have corrected them.

The worked case: a verdict table was built by taking the **most recent** command
on each machine. Right field, right machine, structured, untruncated — every
quality signal worth demanding, satisfied — and still the wrong row, because the
most recent commands were the pool manager's own probes rather than the lanes'
jobs. One lane would have been told its **live** job had passed.

Follow the consequence: told it passed, that lane's correct next step is to
release its machine; releasing makes the machine eligible for parking; parking
wipes the tmpfs holding the only copy of its log, because its local driver had
already died. **The failure is not "wrong answer" — it is "wrong answer whose
natural next action destroys the evidence that would have corrected it."**

Three things follow:

- **Triage by blast radius, not by likelihood.** A wrong exit code is noise. A
  false *completion* on live work is not, and the two are equally easy to emit.
- **The mitigation is a second derivation with a different failure mode, not
  more care applied to the first.** One lane read completion from the driver
  process on the machine — sharing no mechanism with a control-plane lookup — so
  a contaminated table and a live process **disagree loudly** rather than
  agreeing silently. Care does not scale; independent derivations do.
- **Two derivations of the same fact fail differently, so keep both.** A reading
  from *source* is a standing claim that goes stale silently if the source
  changes. An *observation* on a live run is dated evidence that cannot go stale
  but cannot generalise. Whichever way the world moves, one of them survives.

### Prefer rules that degrade safely

A field that means *passed*, *failed*, or *not finished yet* depending on a
second field will be read alone. Two ways to write that rule:

- *"Trust the code only when the status is terminal."* Requires the reader to
  know why, and fails silently for anyone who does not.
- *"Always query the pair."* Followable without understanding, and correct even
  for someone who never reads the reason.

Prefer the second and put the explanation **underneath as justification, not
above as a prerequisite**. The evidence for this is that the one person who got
it right had never heard of the sentinel — they queried the pair because they
also wanted the elapsed time. Safety arrived as a side effect of convenience,
which is exactly what a well-shaped default buys you.

## Two coordination-level failures

### A branch's green build proves the branch, not the trunk
Two PRs, each correct, each green, touching different lines, merged cleanly —
and the *combination* did not compile. One added a struct field and updated
every call site that existed; the other added a new call site on a branch cut
before that. No textual merge can see this and no branch-level check can predict
it. **Run the full build on the trunk after merging**, especially after adding a
field to a widely-constructed type.

Make "widely-constructed" measurable rather than a judgement call:

```sh
git grep -l 'TypeName {' -- '*.rs' | wc -l    # 81 = stop-the-line, 12 = warn
```

Take the count **at merge time on the merge result** — it grew 71 → 81 during a
single evening, and the growth is exactly what makes the type dangerous.

### Do not assign a detection task without checking the event is observable

A coordinator gave its pool manager two escalation triggers, one of which was
"the last machine is claimed **and another lane wants one**". The pool manager
accepted it and built a watcher. Both missed that the watcher **could not see
the second half**: it reads cloud tags, and tags cannot distinguish *fully
utilised* from *starved*, because the difference is entirely whether another
request exists — which is invisible from outside. The watcher therefore fired on
the only half it could see and reported a shortage that did not exist.

The failure is symmetrical and worth naming on both sides:

- **Assigning:** before handing someone a "tell me when X happens", ask what
  they would have to observe to know X happened, and whether they can.
- **Accepting:** before agreeing to detect something, work out which signal
  would carry it. If you cannot name one, say so at the time — not after the
  first false alarm.

The honest resolution here shortened the list: the watcher now reports the three
things it genuinely observes (utilisation, a wakeable shortfall, a machine
returning) and the coordinator owns both escalation triggers. **Dropping a state
you cannot observe beats approximating it** — an approximation of an
unobservable event is indistinguishable from a working detector right up until
it matters.

#### Levels and edges: why polling faster is the wrong fix

Related, and the mechanism behind most "my watcher missed it" bugs. A machine
was released and immediately re-claimed by the same lane inside one polling
interval. The watcher tracked the *count of free machines*, which went 0 → 0, so
there was no edge to see. The transition was not merely rare — it was
**invisible by construction**, because a count is a **level** and the thing that
happened was an **edge**.

Halving the poll interval does not fix this. It narrows the window without
closing it, because **the window is defined by the sampler, not by the event**.
Any level-sampler has one.

> If you need to detect a *transition*, watch the transition. Deriving it from a
> level has already thrown the information away.

Here `Feature=lane-a → Feature=lane-b` is a distinguishable edge that a free-count
never encodes. The cheap alternative is usually better than either: **have the
participant tell you.** A one-line message from whoever caused the transition is
free, exact, and cannot race — and it is the mechanism, with the watcher as a
backstop rather than the other way round. Twice in one session a "shorter poll"
was the wrong answer to a structural race.

### Tell agents facts, not conclusions
"The box is free", "all four have the fix", "it picks up the fix automatically",
"it's seconds of CPU, not a compile" — four confident briefings, all wrong, each
because the speaker asserted a mechanism they had not checked. Two were caught
only because the receiving agent verified instead of complying.

Brief with the check, not the conclusion: *"I believe it's free — confirm with
`pgrep` before you act"* costs one line and survives being wrong.
