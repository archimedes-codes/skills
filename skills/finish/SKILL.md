---
name: finish
description: Use when a plan or feature branch is ready to merge into main (e.g. user says "merge this", "ship it", "finish up", or "land this").
---

# Finish

Complete the plan lifecycle: validate the PR/branch via subagents using `check-pr`, merge into main, sync local main, and clean up roadmap documents.

## Core Architecture: Subagent Delegation

> ⚠️ **DISPATCH GUARD — NO MANUAL POLLING OR CODE EDITING IN MAIN AGENT**
>
> - **Delegate all PR validation, comment resolution, and CI watching to `general` subagents using the `check-pr` skill.**
> - **DO NOT run repeated `sleep` / polling loops (`gh pr view --json statusCheckRollup`, `sleep 20`, etc.) in the main agent context.**
> - The subagent handles polling, checks, and fixes internally and returns a clean, structured readiness report to the main agent.

```
Main Agent (Finish Orchestrator)
  │
  ├── 0.  Determine Merge Mode (PR exists vs Direct Merge) + capture FEATURE_TIP
  │
  ├── 0b. Confirm PRIMARY worktree — HARD GATE, stops a linked worktree merging into itself
  │
  ├── 1. PR Path: Delegate to general subagent running `check-pr`
  │        ├── Inspect reviews, comments & threads
  │        ├── Fix any issues & resolve threads
  │        └── Watch CI checks to completion (no main agent polling!)
  │
  ├── 2. If pending human reviewers: Prompt user (ask tool)  ← opt-in key only; approval: does NOT cover it
  │
  ├── 3. Merge PR (`gh pr merge --squash --delete-branch`) — local+remote, unless a worktree holds it
  │        ├── 🔒 GATE: PR must be TOTALLY GREEN — every check passed, none missing/queued/SKIPPED
  │        └── confirm the LOCAL branch actually went
  │
  ├── 4. Sync local main (`git checkout main` — MUST succeed)
  │
  ├── 4b. Remove leftover worktrees — enumerate ALL, never filter by name
  │
  └── 5. Check for leftover repo run files & report summary
```

---

## When to Use

- After a plan's work is complete and ready to land on main
- When the user says "merge this", "ship it", "finish up", or "land this"
- After `implement` has opened a PR, or after a review loop is clean

**Don't use when:**
- Design isn't approved yet — use `research` (its Path B)
- Work is incomplete — finish implementation first

**Standing answers:** read `AGENTS.md` for `## Standing answers` before any `ask` in this skill. This
skill owns `merge-mode` and, by opt-in only, `pending-reviewers` (`wait` / `merge-anyway`); it inherits
`delivery` from the handoff it was called with. **`approval: auto-approve` does not cover the
pending-reviewer fork** — it needs its own line. [Standing Answers](../research/guides/guide-standing-answers.md).

---

## Process

### Step 0: Determine Merge Mode

Check whether an open PR exists for the current branch. **Capture the branch tip here** — step 4b needs it, and by then the branch is gone:

```bash
CURRENT_BRANCH=$(git branch --show-current)
FEATURE_TIP=$(git rev-parse HEAD)     # before any merge; 4b's only reliable reference point
gh pr list --head "$CURRENT_BRANCH" --state open --json number,title,url --jq '.[0]'
```

- **PR exists** → Follow the [PR Merge Path](#pr-merge-path) (Steps 1–5).
- **No PR exists** → Follow the [Direct Merge Path](#direct-merge-path).

### Step 0b: Confirm You Are in the Primary Checkout (hard gate)

**Run this before entering either path.** `finish` runs `git checkout main` and then merges into it.
In a **linked** worktree — which is where `trees-and-branches` tells you to do the work
(`../repo-feature-payments`) — that checkout **cannot succeed**: only one worktree may hold a branch,
and the primary checkout already holds `main`.

```bash
ROOT=$(git rev-parse --show-toplevel)
COMMON=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
if [ -z "$COMMON" ]; then COMMON=$(git rev-parse --git-common-dir); fi   # git < 2.31: may be RELATIVE
case "$COMMON" in /*) : ;; *) COMMON="$ROOT/$COMMON" ;; esac
if [ "$COMMON" = "$ROOT/.git" ]; then echo "PRIMARY — safe to merge"; else echo "LINKED worktree — STOP"; fi
```

The `case` arm is load-bearing, not tidiness: the pre-2.31 spelling returns a path relative to the
toplevel, so comparing it unresolved reports **LINKED for the primary checkout** and blocks every
normal run. And do not write the fallback as `a || b && c` — that parses as `(a || b) && c`, so the
fallback always runs and clobbers the good value.

**If it reports LINKED, STOP. Do not continue "because the next command exited 0."** Measured end
state when this gate is skipped, run verbatim from a feature worktree:

| Step | Command | What actually happens |
|---|---|---|
| 4 | `git checkout main` | `fatal: 'main' is already used by worktree at …` — **exit 128** |
| 5 | `git merge --squash "$CURRENT_BRANCH"` | *"Already up to date"* — merges the branch **into itself**, exit **0** |
| 6 | `git push origin --delete "$CURRENT_BRANCH"` | **succeeds** — the remote branch is gone |
| 6 | `git branch -D "$CURRENT_BRANCH"` | fails, the worktree still holds it |

The exit-128 step is the only one that fails, and nothing gates on it, so the run reads as success
while `main` never received the work and the remote branch was deleted. The commit survives in exactly
one place: the leftover worktree. **Report it and stop** — `git worktree list` names the primary
checkout (it is the first entry), and the user can run `finish` there with `git -C <primary> …`.

> 🔒 **Gate: do not run any merge, push, or branch delete until that check prints PRIMARY.**

> **When no PR exists:** If context is clear (e.g., clean review completed on a feature branch), proceed with direct merge. If ambiguous, ask the user using `ask`:
>
> **Two things settle this before you ask.** An inherited decision — `implement` and `review` name the
> delivery fork in the handoff they pass down — and a standing answer in `AGENTS.md` (`merge-mode`:
> `pr-then-merge` / `direct`, or `delivery`: `open-pr` / `merge`). Either one means act and say which
> you acted on, in one line. A value outside the legal set is not an answer: ask. See
> [Standing Answers](../research/guides/guide-standing-answers.md).
>
> ```typescript
> ask({
>   questions: [{
>     id: "merge-mode",
>     question: "No open PR found for this branch. What would you like to do?",
>     options: [
>       { label: "Open a PR then merge" },
>       { label: "Merge directly without PR" },
>       { label: "Cancel" },
>       { label: "Always do this — record it in AGENTS.md" }
>     ],
>     description: "**Always do this** writes `merge-mode: pr-then-merge` or `merge-mode: direct` under `## Standing answers` in `AGENTS.md`, appends and commits it in this turn — no second confirmation."
>   }]
> })
> ```

---

## PR Merge Path

### 1. Validate & Watch PR via `check-pr` Subagent

Dispatch a `general` subagent to execute the `check-pr` skill workflow. The subagent inspects reviews, resolves threads, applies fixes if needed, and monitors CI until terminal completion:

```typescript
subagent({
  agent: "general",
  task: `Execute the check-pr workflow for PR #${PR_NUMBER} on branch ${CURRENT_BRANCH}:
1. Inspect review decision, reviewer statuses, and unresolved review threads.
2. If there are unresolved review comments or actionable bot feedback, fix them, run tests, commit, push, reply to comments, and resolve the threads.
3. Watch CI checks until ALL checks reach terminal COMPLETED status (using 'gh pr checks ${PR_NUMBER} --watch' or polling inside this subagent).
4. If any CI checks fail, investigate logs ('gh run view --log-failed'), apply fixes, push, and re-watch.
5. Return a readiness report:
   - All review threads resolved (yes/no)
   - Review decision (APPROVED / CHANGES_REQUESTED / REVIEW_REQUIRED / null)
   - Pending human review requests (list of users/teams)
   - Final CI check conclusions — report EVERY check's name and conclusion, and count them. Distinguish SUCCESS from SKIPPED from NEUTRAL from a MISSING required check: a check that never ran is NOT a pass. State the numbers ("9 SUCCESS, 1 SKIPPED, 0 failing, 0 missing").
   - Mergeability status (MERGEABLE / CONFLICTING / DIRTY)
   - Final verdict: READY TO MERGE or BLOCKED (with reasons).
     **READY TO MERGE requires ALL of:** mergeability MERGEABLE · zero failing checks · every
     check accounted for as SUCCESS or an explicitly-allowed SKIPPED · no unresolved threads ·
     review decision not CHANGES_REQUESTED. A check that is missing, queued, or still running is
     BLOCKED, not green — report what is outstanding and how long it has been waiting.`
})
```

### 2. Handle Human Reviewers & Blockers

Review the subagent's readiness report:

- **If pending human review requests exist:**
  **No umbrella key covers this** — `approval: auto-approve` stops here, and neither does any other.
  Merging over a pending human review bypasses a person's process, and this gate exists so the agent
  cannot route around it. So it asks **unless** `AGENTS.md` opts in by name:

  - `pending-reviewers: wait` → do not merge. Report who is outstanding and stop. This is the default
    behaviour and the safe one; the key exists so a repo can state it rather than have it assumed.
  - `pending-reviewers: merge-anyway` → merge, and say in one line that you did so against a pending
    review, naming the key and the reviewer. That line is mandatory: it is the only record that the
    gate was crossed on purpose.
  - **Key absent, or a value outside those two → ask.** Never infer this fork from `approval`, and
    never infer it from a reviewer being a bot.

  Ask the user via `ask`:
  ```typescript
  ask({
    questions: [{
      id: "pending-reviewers",
      question: "@<reviewer> has not submitted their review yet. Wait or merge anyway?",
      options: [
        { label: "Wait for review" },
        { label: "Merge anyway" }
      ],
      recommended: 0
    }]
  })
  ```
  If the user chooses to wait, stop and report.

- **If review comments or CI failures remain:**
  The subagent must resolve them before merging. Every unresolved comment blocks merge unless explicitly overridden by user.

### 3. Merge the PR

> 🔒 **GATE — the PR must be totally green before this merge, and "green" has one definition.**
>
> Every check that ran passed, **every check that should have run ran**, and nothing is missing,
> queued or still running. `SKIPPED` is **not** a pass: a required check that never executed is the
> false-green this gate exists to catch, and it is indistinguishable from a pass in a summary line
> that says "all green". Count the checks and name any SKIPPED one before you merge — a path-filtered
> skip is legitimate and you may proceed past it once you have said which; a check absent because CI
> never started is BLOCKED.
>
> **Not green → do not merge.** Report BLOCKED with the outstanding checks and stop. The caller
> (`implement`) reads this verdict and **must not claim the Session done** on a run that did not
> ship — a card advanced by a red merge is worse than a card left waiting, because it tells a person
> the work landed.

Once the subagent confirms the PR is clean, approved/cleared, and CI is green:

```bash
gh pr merge "$PR_NUMBER" --squash --delete-branch
```

`--delete-branch` deletes the **local and remote** branch (its own help text says so) — but git refuses
to delete a branch a **linked worktree** has checked out, so on that path the local half cannot
succeed. Do not treat the flag as proof the local branch is gone; verify it:

```bash
git branch --list "$CURRENT_BRANCH"     # empty = gone; non-empty = something still holds it
```

If it still exists, that is Step 0b's situation surfacing late: go to 4b, check the worktree for
unmerged work, clear it, then delete the branch. Never `git branch -D` while you are standing on the
branch itself — in the primary checkout too — git refuses with `cannot delete branch '…' used by
worktree at …`; step 4's `git checkout main` is what moves you off it.

*Note: Use squash merge by default. If the project/user prefers merge commits, use `--merge`.*

### 4. Sync Local Main

```bash
git checkout main || { echo "STOP: cannot check out main — not the primary worktree (Step 0b)"; exit 1; }
git pull origin main
```

A failure here is not noise to continue past: it means the merge target was never reached, and the
next command would merge the branch into itself. Step 0b exists to catch this earlier; this guard is
the backstop, because it is the only place the failure becomes visible.

### 4b. Remove Leftover Worktrees

A parallel wave creates one worktree and branch per task (`feature/<topic>-taskN`, per
`trees-and-branches`); the run itself may also live in a `feature/<topic>` worktree. A successful wave
removes its own, so anything still present is debris — and it outlives the merge, because git
**refuses** to delete a branch a worktree has checked out. `gh pr merge --delete-branch` asks for the
local delete, receives that refusal, and carries on; `git branch -D` gets the same refusal. So the
leftover worktree is what strands both the directory *and* its branch.

Enumerate **every** worktree. Do **not** filter by a name pattern:

```bash
git worktree list
```

> ⚠️ **Never scope this to `*-taskNN`.** Branches are created as `feature/<topic>-task$n` from
> `for n in 1 2 3` — `task1`, **unpadded** — while plan *files* are zero-padded
> (`-taskNN-<slug>.md`). A literal `*-taskNN` glob matches neither the real branches nor the real
> directories: the loop body runs zero times, the step reports "no leftovers", and every worktree on
> disk survives. The feature worktree is matched by no task pattern at all, and it is the one most
> likely to hold the only copy of the work.

For **each** entry that is not the primary checkout, ask whether it shipped:

```bash
git merge-base --is-ancestor <branch> "$FEATURE_TIP"   # 0 = shipped, 1 = unmerged work
git log --oneline "$FEATURE_TIP..<branch>"             # what would be lost
git -C <worktree> status --porcelain                   # uncommitted edits
```

Test against `$FEATURE_TIP` (step 0), **never against `main`**: this merge is a squash, so no task
branch is an ancestor of post-merge `main`, and every branch — including the ones that shipped — would
read as unmerged. The captured tip is also the only reference left once `--delete-branch` has removed
the remote feature branch.

**Unmerged commits or uncommitted edits are work nobody shipped — report them and stop before removing
anything.** A worktree with a non-empty `status --porcelain` or a non-empty log is not debris, it is a
backup. Only after confirming nothing is lost:

```bash
git worktree remove <worktree>        # refuses while dirty; never --force past that
git branch -D <branch>                # only once the worktree is gone
git worktree prune                    # clears registrations left by an earlier rm -rf
```

`git worktree remove` refuses on uncommitted **or untracked** work, but **gitignored build output does
not block it** — a populated `target/` or `node_modules/` never forces `--force`. If it refuses,
something real is uncommitted: read it before forcing.

No leftover worktrees → say so in one line and continue. That never gates the merge — **but a worktree
holding unmerged work does: report it rather than removing it.**
```

No task worktrees → say so in one line and continue. This never gates the merge.

### 5. Clean Up Leftover Run Files & Final Report

Plans, status files, grounding reports and follow-ups are **not in the repo**. They live on the Task card as artifacts, with scratch copies under `~/.cache/agent-plans/<feature>/`. So this step has no repo deletions to make in the normal case.

1. **Check for leftover repo files** from an older run that wrote into `docs/roadmap/`:

   ```bash
   leftovers=$(git ls-files -- docs/roadmap 2>/dev/null; git ls-files --others --ignored --exclude-standard -- docs/roadmap 2>/dev/null)
   printf '%s\n' "$leftovers" | sed '/^$/d'
   ```

2. **If nothing is listed**, say so in one line and continue to the final report.

3. **If files are listed**, do not delete them yet. For each file, decide:
   - **Its content is a plan, status file or follow-ups** → the card should hold it. Check with `get_artifact` on the card (`list_board` names the card). If the card copy exists and is current, the repo copy is redundant. Ask the owner before deleting.
   - **Its content is a finding that is not on any card** → fold it into `docs/features/<feature>.md` or an ADR first, and stage that file yourself with `git add -- <target>`.
   - **Only then** delete it with `git rm -- <path>` and commit `docs: remove leftover roadmap file <name>`.

Never glob-delete `docs/roadmap/*`. Each file gets its own decision, because a file the repo still tracks may be the only copy of something.

**Card pointers:** if the card's `spec_path` names a file you are removing, clear it with `edit_task(task_id, spec_path: null)`. An explicit `null` writes NULL. Never use `""`. Omitting the field keeps the stale pointer.

---

## Direct Merge Path (No PR)

When merging directly without a PR:

1. **Verify branch**: Ensure not already on `main`.
2. **Dispatch validation subagent**:
   ```typescript
   subagent({
     agent: "general",
     task: `Validate branch ${CURRENT_BRANCH} before direct merge:
1. Check AGENTS.md or CLAUDE.md for project build, lint, and test commands.
2. Run validation suite (e.g. npm test, make lint, cargo test, etc.).
3. Report pass/fail result — name each command, its exit code, and its pass count. A suite that discovered no tests exits 0 and is a FAIL, not a pass: report a zero pass count as BLOCKED.`
   })
   ```
   > 🔒 **GATE — red validation does not merge.** A non-zero exit, a failing lint, or a zero pass count
   > stops here. Report BLOCKED with the failing command and its output tail, and do **not** run step 3.
   > This path has no CI to fall back on, so the subagent's run is the only evidence the merge would be
   > green — "report pass/fail" without a gate means a red suite merges and the caller then claims a
   > shipped run that was never green.
3. **Squash-merge into main**:
   ```bash
   git checkout main || { echo "STOP: cannot check out main — not the primary worktree (Step 0b)"; exit 1; }
   git merge --squash "$CURRENT_BRANCH"
   git commit -m "feat: [plan summary]"
   git push origin main
   ```
   This path is where the linked-worktree failure is most destructive: without the guard, the failed
   checkout leaves you on `$CURRENT_BRANCH`, `git merge --squash "$CURRENT_BRANCH"` then answers
   *"Already up to date"* and **exits 0**, and the commit + push publish a main that never received the
   work. Step 0b is the gate; this `||` is the backstop.
4. **Delete local & remote feature branch**:
   ```bash
   git push origin --delete "$CURRENT_BRANCH"
   git branch -D "$CURRENT_BRANCH"
   ```
5. **Remove leftover worktrees** — same as step 4b above: enumerate **all** of them, never a name
   pattern. Both a wave's task worktrees and the `feature/<topic>` worktree survive this path. If a
   worktree held `$CURRENT_BRANCH`, step 4's `git branch -D` **errored** (`used by worktree at …`)
   with nothing gating on it, so confirm with `git branch --list "$CURRENT_BRANCH"` rather than
   assuming it went.
6. **Check for leftover run files** (Step 5 above).

---

## Summary Report

Present the final confirmation to the user:
- PR merged (with link) or direct branch merged
- Local `main` branch synced with origin
- Leftover worktrees removed — list each path removed, or "none remaining" (from `git worktree list`, not from a name pattern)
- Any worktree that held **unmerged work**: named, NOT removed, and reported as needing a decision
- Feature branch gone — confirm with `git branch --list "$CURRENT_BRANCH"`, since a worktree can hold it
- Roadmap doc cleaned up
- Any durable architecture notes documented

### The verdict line — always the last thing you print

`finish` **never calls `mark_done`** and never loads `wrap-up`: it merges and reports, and the board
belongs to whoever called it. But that caller decides whether to claim by reading **your** report, so
the verdict is part of the output contract, not a courtesy. Print exactly one of:

```
VERDICT: SHIPPED   <branch> → main as <merge sha or PR url> · CI <n> SUCCESS, 0 failing
VERDICT: BLOCKED   <reason> · nothing merged · <what is outstanding>
```

- **SHIPPED** — the merge landed **and** the green gate passed. The caller may claim.
- **BLOCKED** — a red gate, a conflict, a failed checkout, or unmerged work you refused to remove.
  Nothing was merged. **The caller must not claim a shipped run** and must not say the work landed.

Never print SHIPPED for a merge you did not verify reached `main`. The exit-128 trap in Step 0b is
exactly a run that reads as success while `main` received nothing.
