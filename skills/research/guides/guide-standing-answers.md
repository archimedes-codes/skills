# Standing Answers — decisions a repo pre-answers instead of asking

The pipeline's forks are few and they recur. "Review loop or open a PR?" is asked at the end of
`implement`, again at `review` Phase 8, again at `finish` — because nothing remembers that you
answered it. A standing answer is the memory: a line in the repo's `AGENTS.md` that says what this
project wants, so the agent **acts and says so in one line** instead of asking.

This guide is the single source for three things: the **key registry**, the **precedence ladder**,
and the **write-back** rule. Every skill that asks points here. Nothing else in the kit restates
them, so there is one place to change when a fork is added.

## Why this is not the same as "just be quieter"

Two failures look alike and are not:

| Failure | Example | Fixed by |
|---|---|---|
| **Run memory** — answered twenty tool calls ago, in this same chain | `implement` chose `review-loop`; `review` asks again | The caller **names the fork in the handoff** it passes down. No writing needed |
| **Project memory** — this repo always does X | Every run asks whether to mirror to the tracker | A standing answer in `AGENTS.md` |

Fixing only the second leaves the first: a chain still asks once per hop. Fixing only the first
leaves the second: every *new* session re-asks. **Do both.** The ladder below is the whole design —
run memory outranks project memory outranks asking.

## The registry

A **key** names a fork. A **value** is one of that fork's legal options, spelled exactly as below.

| Key | Asked by | Legal values | What it pre-answers |
|---|---|---|---|
| `mode` | `implement` COARSE Step 0 | `autonomous`, `checkin` | Per-wave check-ins on a multi-wave run |
| `after-tasks` | `implement` → *Review → PR → Finish* | `review-loop`, `open-pr`, `finish` | The fork once every task is complete |
| `delivery` | `review` Phase 8 | `open-pr`, `merge` | PR vs merge after the review loop exits |
| `merge-mode` | `finish` Step 0 | `pr-then-merge`, `direct` | The no-open-PR branch |
| `tracker-mirror` | `research` Phase 5, `specify`, Durable Capture | `github-issue`, `jira`, `skip` | "Create a GitHub issue and file it there?" |
| `approval` | `specify` HARD BREAK, `research` Phase 4 | `ask`, `auto-approve` | The human approval gates |
| `next-after-audit` | `codebase-improvement` Phase 6 | `implement`, `save`, `revise` | The audit's pipeline handoff |
| `pending-reviewers` | `finish` Step 2 — **opt-in, never implied** | `wait`, `merge-anyway` | Merging over a pending human review |

**One fork per key. There is no umbrella key.** A single `auto: everything` line is the tempting
shortcut and it is the wrong one: it makes an agent's later decisions unauditable, because you
cannot tell which question it answered itself and which you never saw. Seven keys cost nothing you
can feel at an `ask` and they keep the record legible.

**A new fork needs a key here first.** If a skill grows an `ask` that no key covers, either give it
a row in this table or record in this guide why it is deliberately uncovered. An uncovered `ask` is
not a bug — it is a fork you have not decided how to pre-answer yet, and the difference has to be
written down or the next reader cannot tell them apart.

### The one fork deliberately left uncovered

`finish` Step 2's **pending human reviewers** — *"Wait for review" / "Merge anyway"* — has no key in
the table above, so **`approval: auto-approve` does not cover it.** Every other fork here is
recoverable: a wrong `delivery` costs a branch, a wrong `after-tasks` costs a review cycle. Merging
over a pending human review bypasses a person's process, and that gate exists precisely so the agent
cannot route around it.

**It is still pre-answerable, but only by its own explicit key.** A repo that wants it must write
`pending-reviewers: merge-anyway` (or `wait`) under `## Standing answers` — one line, one fork, never
an umbrella. `approval: auto-approve` does **not** imply it, and no other key does either. `wait` is
the honest default: it stops the merge, reports what is outstanding, and hands the card to a person.

A value that is neither `wait` nor `merge-anyway` is not an answer — ask.

## Precedence — evaluated before every `ask`

Stop at the first rung that answers:

1. **An explicit instruction in this conversation.** Always wins. A standing answer never
   overrules what the person just said in this session, and it is never a reason to re-litigate an
   instruction they already gave.
2. **This run's own recorded answer.** A COARSE run's status file `mode:` field, or the fork a
   previous skill named in the handoff text it passed down the chain. More specific than the
   project, so it outranks it — a run that chose `checkin` does not get overruled by
   `mode: autonomous` sitting in `AGENTS.md`.
3. **The project's standing answer.** `AGENTS.md` / `CLAUDE.md`, matched per the next section.
4. **Ask** — and the ask carries the write-back option (below), so answering it can end the
   recurrence instead of only ending this instance.

**Acting on a rung 2 or rung 3 answer always costs one line, and the line names its source.** The
line is not politeness; it is what lets you catch the answer being wrong before it costs a review
cycle. `Acting on `after-tasks: review-loop` from AGENTS.md — running the review loop.` A silent
decision is the failure this whole design is trying to remove, wearing a different hat.

## Matching — three outcomes

| `AGENTS.md` says | Do this |
|---|---|
| Key present, value is a **legal** value for that fork | **Act** on it, then the one line above |
| Key present, value is **not** one of the fork's legal values | **The key is absent.** Ask once, and offer to repair the line |
| Key **absent** | **Ask**, with the write-back option attached |

The middle row is the safety, and it is easy to get wrong in the tempting direction. A stale,
renamed or half-edited line — `after-tasks: ship-it` — must **not** be coerced into the nearest
legal value. Guessing here means the agent does something the line never said, silently, on the
strength of a line that was supposed to prevent guessing. Treat it as absent, ask, and then offer to
fix the line so the next run does not ask again.

Matching is on the **key and value text**, not on the ask's prose. Option labels change; keys and
values do not.

## Write-back — "Always do this"

Every `ask` in the pipeline gains one mechanical extra option:

```
{ label: "Always do this — record it in AGENTS.md" }
```

Selected, it is executed **in the same turn**, in this order:

1. **Act on the choice you just made.** The write-back never defers the work.
2. **Print the exact line and the section it goes in** — key, value, and where.
3. **Append it** to `## Standing answers` in `AGENTS.md`, commit it, report the diff.

**No second confirmation.** Selecting the option *was* the say-so; asking "should I record this?"
directly after "always record this" is the exact annoyance this design exists to remove.

Create the section lazily, on the first write — a repo that never uses the feature never carries an
empty heading.

If `AGENTS.md` does not exist, create it with just this section. If `CLAUDE.md` is the repo's
file and `AGENTS.md` is not, write to whichever the repo already has rather than forking two
instruction files — the registry does not care which name the file carries.

### The section

```markdown
## Standing answers

Pre-answered decisions for agent sessions in this repo. One fork per line:
`<key>: <value>`. An agent holding a key here acts on it and says so in one
line instead of asking. Legal keys and values:
`~/.agents/skills/research/guides/guide-standing-answers.md` — a value that is
not legal there is ignored, not guessed.
```

Written as fenced lines under `## Standing answers`, one fork per line:

```
after-tasks: review-loop
tracker-mirror: github-issue
```

## What this does not do

- **It is not a permission.** A standing answer changes what the agent *asks about*, not what it may
  reach for. The file-policy layers are unaffected and a standing answer never loosens one.
- **It is not enforced.** An agent that skips the registry still runs; the line in `AGENTS.md` is a
  delegation honoured by the prompt, not a setting the harness applies. Read the one-line record it
  leaves in the transcript — an absent record on a fork you have pre-answered is the skill going
  wrong, and the fix is to say so, not to add a second copy of this guide.
- **It does not survive being wrong quietly.** Every acted-on answer costs one line naming its
  source, so a bad line is visible within a turn. `AGENTS.md` is version-controlled and reviewed
  like the rest of the repo; a standing answer is a decision about how work happens here, and it
  belongs in that history.

## Honest limits

- **Seven keys is a guess, not a measurement.** The set covers the forks observed across this kit's
  pipeline. It will grow, and every addition must be one fork per key or the record stops being
  legible.
- **The registry lives in `research/`, not in a neutral home**, because `guide-durable-capture.md`
  already established that precedent and skills resolve guides by relative path. It is a
  shared guide that happens to sit in one skill's directory. If that keeps stinging, the fix is a
  `shared/` directory, not a copy of this file into each skill.
- **Nothing verifies a value is still legal after a skill changes.** Rename a fork's value here and
  an `AGENTS.md` line holding the old one becomes row 2 of *Matching* — absent, ask, offer repair.
  That is the designed behaviour, not a leak, but it does mean a value rename costs one question.
- **`approval: auto-approve` is genuinely risky and it is in the table.** It pre-answers `specify`'s
  HARD BREAK and `research`'s Phase 4 stop — the two gates whose whole job is a human looking at the
  output before it moves. That is a deliberate choice made by the repo's owner, recorded in
  `AGENTS.md`, and version-controlled; it is not a default. `pending-reviewers` is excluded from it
  and must be opted into by name.