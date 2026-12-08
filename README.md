# Skills and agents

A set of agent skills and subagents for a coding harness. The skills form a pipeline that turns an
idea into a reviewed, merged change. Plans and task state live on a **Task board** when one is
available, so the handoff between sessions does not depend on any one machine.

## The pipeline

```
Small scope:  research → specify → implement → review → finish
Large scope:  research → implement (COARSE: waves of tasks) → review → finish
```

- **research** — investigates before deciding. Path A gathers evidence; Path B designs with you one
  section at a time. Writes no plan.
- **specify** — the only writer of a plan: the spec (what and why) and the plan (tasks, file paths,
  test steps) in one document. Attaches the plan to the Task card.
- **implement** — executes a plan. LIGHT path for one plan; COARSE path for a block of tasks split into
  waves that run in parallel worktrees.
- **review** — a structured review of a change, with fixes applied only after you choose.
- **finish** — checks CI and reviews, merges, and syncs main.

Supporting skills: **wrap-up** (closes a session: attaches its documents to the card, advances the card,
claims the Session done — called by the stage skills with a closing manifest),
**update-task-with-findings** (writes durable output onto a card), **add-idea-to-backlog** (records an
idea as a card instead of designing it on the spot), **check-issue** and **check-pr** (read-only
triage of an issue, and inspection and resolution of a pull request), **codebase-improvement** (audits
a codebase and produces a dated report), **systematic-debugging**, **test-driven-development** and
**trees-and-branches** (process skills the others rely on).

## Standing answers — the pipeline stops re-asking

Every stage's forks (autonomous vs check-in, review loop vs open a PR, PR vs merge, mirror to the
tracker) are resolved through one ladder before any question is asked: **an instruction in the
conversation, then this run's own recorded answer, then the project's standing answer in `AGENTS.md`,
then ask.** Act on a standing answer and say so in one line naming the key — never silently, and
never by guessing when the stored value is not one of the fork's legal options.

The registry, the precedence rules and the write-back mechanic live in one shared guide:
[`skills/research/guides/guide-standing-answers.md`](skills/research/guides/guide-standing-answers.md).
Answer a question with **"Always do this"** and the agent records it under `## Standing answers` in
the repo's `AGENTS.md`, in that turn.

## Where things are kept

| Document | Kept in | Why |
|---|---|---|
| Plan (spec + tasks) | Task card artifact `plan`, scratch copy under `~/.cache/agent-plans/<feature>/` | A plan is not repo history. Nothing in git needs to hold it. |
| Status, follow-ups | Task card artifacts `status`, `follow-ups` | They are run memory, not code. |
| Research report, ADR, feature closeout | The repo (`docs/research/`, `docs/decisions/`, `docs/features/`) | These are records that belong in version control. The card stores only the path. |

**Content and location attachments.** Plans and run records are attached as full markdown, since
nothing else holds them. Repo documents are attached as a single line naming their path, so the
database does not carry a second copy of a file git already versions.

## Agents

Subagents the skills dispatch by name:

- **explore** — fast, cheap local file lookup.
- **researcher** — reads the codebase and the web to ground a plan or report. Read-only except for
  the markdown file it is told to write.
- **general** — implements one task from a plan, with its own worktree and commit.
- **reviewer** — checks specs, plans and code against the repo. Never changes anything.

## Requirements

- An agent harness that loads `SKILL.md` skills and `agents/*.md` subagents.
- For card-backed work: a Task board that exposes `list_board`, `get_task`, `get_artifact`,
  `write_artifact`, `edit_task`, `move_task` and `mark_done` (`mark_done` is the only door a card
  moves **forward** through; `move_task` is backward and sideways). Without one, a plan lives only in
  scratch on the machine where it was written, and the skills say so.
- `git` and, for PR steps, the `gh` CLI.

## Install

Link the skills and agents where your harness reads them:

```bash
git clone git@github.com:archimedes-codes/skills.git ~/Coding/Archimedes/skills
cd ~/Coding/Archimedes/skills
./scripts/install.sh --dry-run    # show what it would do
./scripts/install.sh
```

**Link, never copy.** A copied `SKILL.md` drifts the moment either side is edited, and the agent keeps
loading the stale one with no error anywhere — the failure this repo actually shipped for months. The
installer replaces each skill directory with a symlink into the checkout, so one file serves every
harness path.

**The installer never destroys a skill it does not own.** `~/.agents/skills` is a shared directory:
skills installed from elsewhere live beside the kit's and must survive. It therefore replaces only
this repo's own skills, keeps a real directory that *differs* from the kit (that is either a stale
copy or uncommitted work, and it cannot tell which), and skips the whole root if it is a symlink to
somewhere else. `--replace-copies` overrides the differing-directory case once you know the tree is
clean.

Link the agents too — `./scripts/install.sh` does this, into `~/.config/opencode/agents`.

## Layout

```
agents/    subagent definitions (explore, general, researcher, reviewer)
skills/    one directory per skill: SKILL.md plus its guides, checklists and templates
scripts/   install.sh — links the above into the harness directories
```

## Contributing

A skill is a directory with a `SKILL.md`. Its frontmatter has only `name` and `description`, the
name matches the directory, and the description says when to use the skill, not what it does.
