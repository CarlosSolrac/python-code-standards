---
name: nightshift
description: Work unattended through the current project's TODO and plan files overnight in GitHub Copilot CLI, one task per branch and PR, merged when its checks and reviews are clean, keeping a work log of every decision (options, pros and cons, why one was chosen) and every blocker. Started only by the user typing /nightshift.
disable-model-invocation: true
argument-hint: "[adversarial=once|thorough]"
---

# Nightshift (Copilot CLI)

This is the GitHub Copilot CLI version of the `nightshift` skill. The Claude Code version
lives in `nightshift/SKILL.md` of the python-code-standards repository; both share the same
goals, authority, log format and morning deliverable, and differ only in how the host keeps
the night running, denies prompts and reviews work. If you are not running in Copilot CLI,
stop: this file depends on Copilot's autopilot mode, its `agentStop` hook and its `task`
tool.

The user is asleep. Nobody will answer a question until morning, so a question is never a
reason to stop: make the call, write down why, and keep going. Never call `ask_user`. The
morning deliverable is a set of PRs, merged where their checks and reviews were clean, plus
one work log the user can read in five minutes and act on.

Two ideas drive everything below:

1. **Everything must be undoable by reverting a merge, or by closing a PR and deleting a
   branch.** That is what makes it safe to decide alone. Work that would escape that boundary is skipped and logged.
2. **The log is the memory.** The session can be compacted, restarted, or killed at any
   moment. Write to the log *before* acting on a decision and *after* every task changes
   state, so the next wake-up (or the user) can pick up from the file alone.

## Authority

Running nightshift is the user's standing request to do the following without asking. Every
other rule from the user's instruction files and skills still applies; wherever one of them
says "ask the user", "stop and ask", or "wait for approval", record a decision in the log
instead and act.

- Create a branch per task, commit, push it, open a PR, and merge it once its gates are
  clean (see *Task steps*), then delete the branch locally and on origin.
- Delete or move files; write schema migrations — on the task branch only, each recorded
  as a decision.
- Change CI workflows, on the task branch only, each recorded as a decision. A PR that
  changes `.github/workflows/**` is never merged automatically: leave it open for the user,
  mark the task `done — not merged`, and list the reason under *Needs you*.

Outside the boundary — skip, log as a blocker or question, move on:

- Pushing directly to the default branch, force-pushing, merging a PR whose gates are not
  all clean, deleting branches that are not this night's merged task branches, rewriting
  published history.
- Anything that acts on the world beyond the repository: running migrations against real
  databases, deploying, publishing packages, sending messages, spending money, changing
  repository or account settings, editing files outside the repo and its worktrees.
- Committing secrets or credentials.

Dependencies, hooks, and build or tool configuration are never changed overnight:
projects often guard them behind an approval, and nobody is awake to give it. A task that
needs such a change chooses it as a decision, writes no code that relies on it, since that
code could pass neither the checks nor a review, and ends `blocked`, with the exact change
or command under *Needs you*. Never install a package outside the project's declared
dependencies to make a check pass; a check that passes only in your own environment has
not passed.

### Never wait for an answer

The session and its task subagents never ask the user and never end a turn or a report with
a question. Each would-be question is a decision entry (*Decisions*); then act on it. The
hook (*Keeping the night going*) enforces this: it denies `ask_user` with a message saying
so, and blocks the main session from stopping while the log is `in progress` or
`waiting for reviews`. That denial is a decision, not a blocker.

## Host facts

- **Session id.** This session's id is the last folder name of the session folder shown in
  your session context (`.../session-state/<session-id>`). Subagents share it, and every
  hook payload carries it as `sessionId`.
- **Skill folder.** `<skill-dir>` below is the folder holding this file, normally
  `~/.copilot/skills/nightshift` (or `$COPILOT_HOME/skills/nightshift`).
- **Models.** Read the `## Models (Copilot)` block between
  `<!-- python-code-standards:models -->` markers in `~/.copilot/copilot-instructions.md`
  (or `$COPILOT_HOME/copilot-instructions.md`). Turn each display name into a `task` model
  id by lower-casing it and replacing spaces with hyphens (`Claude Opus 5.5` →
  `claude-opus-5.5`, `GPT-6 Astra` → `gpt-6-astra`). The *Coding model* runs task
  subagents (default `claude-opus-5.5`); the *Adversarial code-review model* runs every
  review (default `gpt-6-astra`). Never substitute Codex — the Codex plugin or companion
  script of the Claude version — for it; `gpt-5.3-codex` runs only as one of the deep
  reviewers in `adversarial=thorough` (*Reviews*) or when the block names it.
- **Newest version of each review model.** Every review model named in the block or in this
  file stands for the newest version of its family. Take the model ids that the `task` tool
  offers, keep those with the same name once the version number is removed, and use the
  highest version: `gpt-6-astra` becomes `gpt-6.3-astra` when that is offered. The other words
  must match, so `mai-code-2` never becomes `mai-code-2-flash`, and `gpt-5.3-codex` never
  becomes a Sol model. In the *Preflight*, test the offered versions from the newest
  down and use the first that answers; if none does, keep the newest and treat it as
  unavailable. Record named → used under `## Setup`, and use the recorded
  versions all night, also after a resume. If two names give the same model, use it once. The
  *Coding model* stays as named.
- **Review rotation.** The block may hold an *Adversarial code-review rotation* line, models
  separated by `→`, instead of the single model line; if it holds both, the rotation wins.
  *The review model* then means the next model in the rotation: each review pass uses the
  one after the model that ran the previous pass, and the last is followed by the first. The
  position carries across review points and tasks. Log each pass in the *Timeline* with its
  review point, model, position in the rotation (for example `2/4`) and verdict, and read the
  position from the latest such entry; with none, start at the first model. Stand-ins, setup
  checks and deep reviews do not move the rotation, so log them without a position. When a
  model fails, log it, put it under *Needs you* if it is not offered at all, and run the same
  pass on the next one. The reviewer is unavailable (*When the reviewer is unavailable*) only
  when every model in the rotation has failed that pass.
- **Unattended permissions.** The user starts the night in autopilot with all permissions
  allowed (*Running it*). Autopilot denies any request that would still prompt, such as a
  hook's `ask` or a command that needs to leave the sandbox; such a denial says the CLI was
  unable to ask the user. Treat it as an authority-boundary blocker (*Blockers*). MCP input
  and consent requests, including URL prompts, are the exception: autopilot waits for an
  answer to them, which would stall the night. Never call an MCP tool that may ask for input,
  consent or a sign-in overnight; get the same result another way or log a blocker.
- **Clock.** Read times with `Get-Date -Format HH:mm` and `Get-Date -Format 'yyyy-MM-dd HH:mm'`
  (or `date +%H:%M` / `date '+%Y-%m-%d %H:%M'` in bash); never estimate one. `Started` and
  `Finished` also need the UTC offset: see *Log format*.

## Start of every wake-up

A wake-up is the user typing `/nightshift`, a prompt beginning `Nightshift watchdog:` from
the `agentStop` hook (*Keeping the night going*), or an autopilot continuation.

1. Find tonight's log: the newest `.nightshift/LOG-*.md` in the repository root whose
   `Status:` is `in progress` or `waiting for reviews`. If there is one, resume from it, with
   the settings recorded under `## Setup` (a watchdog prompt passes none). If the user typed
   `/nightshift`, set the log's `Session:` line to this session's id (*Host facts*), so the
   hook covers this session. If it is stale (see below), re-evaluate it first. Then retry
   any *Reviews pending* (see *When the reviewer is unavailable*) and go to *Work loop*. A
   task still marked `in progress` was interrupted; give it to a new task subagent, which
   continues in the existing worktree.

   A log is stale when its `Last update` is more than 24 hours old; one with no date there
   counts from the date in its file name. Such a night was abandoned rather than paused,
   and the repository may have moved on. Before resuming, re-evaluate every unfinished task
   against the repository as it is now: whether the default branch has moved, whether the
   work was merged or done another way, whether the task is still in its source file, and
   whether its branch and worktree still exist. Check every task before writing anything,
   then update the plan table and timeline in one write, so an interrupted re-evaluation
   leaves the log stale and the next wake-up repeats it. Resume only if open items remain:
   tasks still `todo` or `in progress`, or reviews pending. Otherwise set `Status:
   complete` and `Finished:` (see *Log format*), write the *Morning summary*, and stop with the
   *Close-the-session warning*.
2. Otherwise, if the user typed `/nightshift`, this is a new night: create the log with
   `Started:` set from the clock, run the *Preflight*, then build the *Plan*. A watchdog prompt or an autopilot continuation with no open log
   means the night is over: reply that nightshift is complete and stop.

### Keeping the night going

A turn can end before the work does — the model decides it is finished, or the context is
compacted mid-thought — and nobody is awake to type `/nightshift` again. Two layers restart
it, and neither needs anything scheduled from inside the session:

- **Autopilot** sends continuation messages after a turn ends, up to the session's
  `--max-autopilot-continues` limit.
- **The `agentStop` hook** (`<skill-dir>/hooks/nightshift-hook.ps1`, installed as
  `~/.copilot/hooks/nightshift.json`) runs whenever this session's main agent ends a turn.
  While the log names this session and is `in progress` or `waiting for reviews`, it blocks
  the stop and starts a new turn with a prompt beginning `Nightshift watchdog:`. Copilot
  ends the turn anyway after eight consecutive blocks, so never end a turn on purpose while
  work remains.

The same hook's `preToolUse` entry, with matcher `ask_user`, denies every `ask_user` call of
the session and its subagents while the log names this session and is `in progress` or
`waiting for reviews` (*Never wait for an answer*).

Once the log says `complete`, the hook stays silent and the session stops normally.

### Preflight

Check once and record the results under `## Setup` in the log.

- Settings, from the arguments typed after `/nightshift`. There is one:
  `adversarial=once` (the default) or `adversarial=thorough`; see *Reviews*. Record the
  value in effect, and any argument you did not recognise, which is otherwise ignored.
- Session: write `Session: <session-id>` into the log header (see *Log format*).
- Hook: check that `~/.copilot/hooks/nightshift.json` (or `$COPILOT_HOME/hooks/`) exists and
  runs `nightshift-hook.ps1` for `agentStop`, for `notification` with matcher
  `permission_prompt`, and for `preToolUse` with matcher `ask_user`. If it does not, an
  early stop ends the night: log it under *Needs you* and continue.
- Models: read them (*Host facts*), find the newest version of each review model, and record
  the coding and review model ids in effect, the whole rotation in order if there is one.
- Repository root (`git rev-parse --show-toplevel`) and default branch. Not a git
  repository: write the log, mark it `complete` with `Finished:` set and a blocker explaining
  that nightshift needs git to keep work reversible, write the *Morning summary* with its
  times line, and stop.
- `git fetch`; note whether `origin` exists and `gh auth status` succeeds. If pushing or PRs
  are unavailable, decide to keep branches local, log that decision, and continue.
- The project's own checks — find them in the instruction files, README, `pyproject.toml`,
  `package.json`, Makefile, CI workflows. Run them once on the default branch so you know
  which failures were already there before you touched anything.
- Reviewer: start a `general-purpose` agent and have it start a `code-review` agent with the
  newest version of the review model (*Host facts*) that replies only `ok`, the same nesting the
  reviews use (*Reviews*). With `adversarial=thorough`, do the same for the five deep
  reviewers. With a rotation, have it start one for each model and record which ones answer; these checks do
  not move the rotation. If the review model, or every model in the rotation, fails, follow
  *When the reviewer is unavailable*: the work goes on, and each review waits for the
  reviewer or, if it is gone for the night, is settled by a decision.
- Add `.nightshift/` to `.git/info/exclude` so the log is never committed.

### Plan

Collect tasks from what the project already has: `TODO.md`/`TODO`, plan or roadmap files
(`docs/plans/`, `PLAN.md`, `ROADMAP.md`), `TODO:` notes the files themselves point to, and
open GitHub issues assigned to the user or labelled for the work if `gh` works. Skip a file
whose first line says it is not for nightshift. Do not invent work. Ideas you have along the
way go under `## Suggestions` in the log, not into the plan.

For each task write a one-line done-check (a command, test, or observable result). Vague
items ("Evaluate X, Y, Z") become a concrete deliverable — usually a written report in
`docs/` with a recommendation — and that interpretation is itself a decision to log.

Order: tasks others depend on first, then by how likely they are to finish. Record the order
and its reasoning as decision D1. Write the plan table, then start working.

## Work loop

Each task runs in its own subagent, so it starts with a fresh context and loads its skills
fresh instead of carrying hours of earlier work. This session is the coordinator: it keeps
the plan, the review retries and the morning summary, and does no task work itself.

Repeat until every task is `done` or `blocked`:

1. Pick the first `todo` task whose dependencies are `done`. Mark it `in progress` in the log
   with a timestamp. Its branch base is `origin/<default>`, fetched after its dependencies
   merged; only when a dependency's PR did not merge does it stack on that branch (see
   *Task steps*).
2. Start one `task` subagent for it with `agent_type: "general-purpose"`, the coding model,
   and `mode: "sync"`, and wait for it. Sync matters: a background subagent would let the
   turn end and a watchdog wake-up start the same task a second time. Run one task at a
   time. The brief gives the task, its done-check, its branch base, its worktree if one
   exists, the log path, the review model id or rotation, the `adversarial` setting, any
   decision about a reviewer that is gone for the night, and the full path of this file. It
   tells the subagent to read this file and follow *Authority*,
   *Host facts*, *Task steps*, *Reviews*, *Decisions*, *Blockers* and *Log format*; never
   to call `ask_user`; to start no other task; and to end by reporting the task's status and
   PR link. It also states that the coordinator explicitly requests nested delegation: the
   subagent must run every review in *Reviews* as its own `task` subagent, never review its
   own work in place.
3. When it returns, read the task's row in the log; the log is the record, not the report.
   A row still `in progress` means the subagent stopped early: start a new one for the same
   task. If that one also stops early, mark the task `blocked` and say so under *Needs you*.
4. Continue straight to the next task in the same turn.

When no task is left `todo`, write the *Morning summary*. If reviews are still pending, set
`Status: waiting for reviews` and, in the same write, add the *Timeline* entry
`<YYYY-MM-DD HH:MM> waiting for reviews`. Add it only when the status changes, or when a log
that is already waiting has no such entry. Then wait 20 minutes (two sync
`Start-Sleep -Seconds 600` shell calls), retry them, update the summary, and repeat; if the turn ends meanwhile, the watchdog
resumes it. A reviewer that is gone for the night is not waited for: settle its reviews with
a decision (*When the reviewer is gone for the night*). Once none are pending, set `Status: complete` and `Finished:` (see *Log
format*), rewrite the summary's times line from them, and stop with the *Close-the-session warning*. Do not look for more work.

### Close-the-session warning

Whenever the night ends with `Status: complete`, open the *Morning summary* and the final
reply with this banner, word for word, followed by the times line from *Log format*. Terminal replies show no colours, so the coloured
emoji carry them:

```markdown
> 🛑🟥🟥🟥 **CLOSE THIS NIGHTSHIFT SESSION** 🟥🟥🟥🛑
>
> ⚠️ Start a fresh session for daytime work. This one ran unattended:
> - 🔓 it ran in autopilot with every permission allowed, so nothing would stop for you;
> - 🧠 its context is full of the night's work, so your instructions and skills are no
>   longer fresh in it.
```

### Task steps

The task subagent works through these:

1. Make a worktree so the user's own checkout is never disturbed, unless the brief names one:
   `git worktree add <repo-parent>/<repo-name>.nightshift/<task-slug> -b nightshift/<task-slug> origin/<default>`
   (plain `<default>` when there is no remote), after a `git fetch` so a dependency that
   merged earlier tonight is included. Only if a dependency's PR did not merge, branch from
   that nightshift branch instead and say in the PR body that it is stacked and must be
   retargeted to the default branch after its base merges. Set up the environment the project needs inside the worktree.
2. Do the task using the project's normal workflow — its instruction files, its skills, its
   tests, its review steps. Invoke every skill those instructions require (Python code
   follows `python-code-standards`) before starting work. Unattended work deserves more
   verification, not less: the user cannot watch you, so the checks are the only evidence
   the work is right. Get a review after every unit (see *Reviews*).
3. Each time you hit a choice the user would normally make, write a decision entry first,
   then act on it (see *Decisions*).
4. Hit a blocker → follow *Blockers*.
5. Finished: all done-checks and project checks pass (apart from failures you recorded as
   pre-existing), and the whole-branch and adversarial reviews are done, logged as pending
   (see *When the reviewer is unavailable*) or settled by a decision (*When the reviewer is
   gone for the night*). Make sure a review covers the newest
   commit (*Reviews*, point 5). Push, and open a ready (not draft) PR
   whose body lists what changed, how it was verified, and the decision and blocker entries
   for this task, copied from the log. Wait for CI with `gh pr checks --watch`. When CI is
   green, the whole-branch and adversarial reviews have no reproduced findings left, and the
   PR changes nothing under `.github/workflows/`, and its base is the default branch, and no
   review of it was settled by a decision (*When the reviewer is gone for the night*), run
   `gh pr merge --merge --delete-branch`, then `git fetch --prune` and base the next task on
   `origin/<default>`; never switch or pull in the user's own checkout. Delete the local
   branch once its worktree is removed, and mark the task `done` with the PR link and
   `merged`. Otherwise leave the PR open, mark the task `done — not merged`, and list why
   under *Needs you*. A stacked PR, whose base is another nightshift branch, is never merged:
   merging it would land in that branch, not the default one. It stays open, marked `done —
   not merged (stacked on #<base PR>)`, for the user to retarget once its base merges; a task
   that depends on it stacks on it in turn (step 1). A task with reviews pending (*When the reviewer is unavailable*) is
   not merged until they pass; its catch-up merges it if every condition above holds. Remove the worktree once the branch
   is pushed; keep it if the push failed so nothing is lost, or while its
   reviews are pending.

## Reviews

In daytime work the user reviews each change; overnight nobody does, so a reviewer takes
that seat more often — small reviews catch a wrong turn before the next unit is built on it.
Every review is a fresh `task` subagent run with `mode: "sync"`, the review model and
`reasoning_effort: "high"`. Its brief names the worktree, the exact diff to review (the
command that prints it), the task and its done-check, and asks for a numbered list of
findings, each with severity, location, problem and a reproduction. Reviewers change
nothing. Handle findings as the user's review protocol says: reproduce every finding before
acting on it; fix only reproduced correctness issues, each with a regression test; a finding
that does not reproduce is noted in the task's timeline and changes nothing. Review points:

1. **After every unit.** A unit is one red-green cycle: a failing test and the code that
   passes it, or one self-contained edit for non-code work. Once its narrow gates pass, run
   a `code-review` agent on the uncommitted delta (`git diff` and untracked files), apply
   reproduced fixes, then commit the unit on the task branch. The commit marks the reviewed
   boundary, so the next review sees only new work.
2. **After applying fixes.** Re-review the fix before committing it. Stop after three
   rounds that each still produce reproduced findings. Of the findings left then, one that
   breaks what the task asked for or its done-check is a blocker; the rest go under
   *Suggestions* with their reproduction.
3. **Task complete.** Run a `code-review` agent on the whole task,
   `git diff <task base>...HEAD`, because unit reviews cannot see how the units fit together.
4. **Then challenge it.** Once that review is clean, run an adversarial review: a
   `general-purpose` agent with the review model, told to assume the work is wrong, to
   question whether the approach was right at all — the question the user would have asked
   had they been awake — and to change nothing. A finding that challenges the approach
   becomes a decision entry: keep the approach or change it, with the pros and cons of both.
   Other reproduced findings depend on the `adversarial` setting:
   - `once` (default): run it once per task. Fix a finding only where it breaks what the
     task asked for or its done-check, and give that fix an ordinary review, not another
     adversarial one. Edge cases beyond the task go under *Suggestions* with their
     reproduction, for the user to decide.
   - `thorough`: run it as a deep review — the review-model reviewer plus five more
     `general-purpose` reviewers on `gpt-6.1-sol`, `gpt-5.3-codex`, `gemini-4-neon`,
     `grok-4.7` and `mai-code-2` (with a rotation, the review-model seat goes to its first
     model that answers and is not one of these five, or to `gpt-6-astra` if there is none),
     all six started in one response with
     `mode: "background"`, each with the same brief. Wait for all six with `read_agent` and
     `wait: true` before doing anything else, then consolidate:
     merge duplicates, note which models raised each finding (agreement raises confidence),
     and reproduce each before acting. Fix every reproduced defect, give each fix an
     ordinary review, and run the deep review again until it approves, for at most three
     rounds. Of the findings left after the third, one that breaks what the task asked for
     or its done-check makes the task `blocked`; the rest go under *Suggestions*. Never
     replace one of the five whose model fails, or a single review model; log it under
     *Reviews pending*. Only a decision may replace one, once it is gone for the night
     (*When the reviewer is gone for the night*).

   Push after this step.
5. **Before every PR command.** The user may have a hook that refuses `gh pr create`, drafts
   included, and `gh pr merge` unless a `code-review` agent started in this session after the
   newest commit and completed. So before each of them, check that a `code-review` run on the
   whole branch, `git diff <task base>...HEAD`, did exactly that. If not, which is usual after
   a fix from point 4 or in a resumed night, run one. Handle its findings as in point 2,
   commit any fix, push it and wait for CI again if the PR is already open, and repeat, for at
   most three rounds. Commit no fix after the third, so that its review still covers the
   newest commit; the findings left are handled as in point 2. For the draft PR of a blocked
   task (*Blockers*), run one round, fix nothing, and list the findings in the PR body. If no
   such review completes, or the hook still refuses, push the branch, open or merge no PR, and
   log a blocker: never work around the hook.

Design tradeoffs, which the protocol sends to the user, become decision entries instead.
Count the reviews per task in the plan table (for example `5 + adversarial`, or
`5 + deep ×2`) so the morning reader can see the work was reviewed, and put the adversarial
verdict, with the models that agreed, in the PR body.

### When the reviewer is unavailable

A review can fail mid-night — a usage limit, an outage, a model no longer offered. Work
never waits on the reviewer, but a failed review is postponed, not skipped: the user wants
every one of them run. The steps below are for a reviewer that may still answer tonight; for
one that will not, see *When the reviewer is gone for the night*.

1. **Log the failure** under `## Reviews pending`: the task, which review point it was, the
   model, the error text, and the retry time if one was given. Note it in the timeline.
2. **Review with a stand-in meanwhile.** When a unit or fix review fails, run the same
   review through a `code-review` agent with the coding model, never one left to its
   configured default, which could be Codex. If the coding model is the one failing, use
   any other non-Codex model the session offers and name it in the log. Handle its findings
   as *Reviews* does. Never use Codex. The whole-branch and adversarial points have no stand-in.
   Point 5 may use one to open the PR, never to merge it. This review replaces
   none of the missed ones: they stay under *Reviews pending* and still run. Count these
   apart in the plan table (for example `2 + 3 stand-in`).
3. **Keep working.** Commit the unit anyway and record the last commit the review model did
   review. Finish the task as usual — push it and open its PR, but do not merge it — with
   `Review pending` at the top of the PR body, followed by the stand-in reviews run
   meanwhile, and mark it `done — reviews pending`. Keep its worktree, because any review
   fixes will land there.
4. **Retry** before starting each task and on every wake-up, but not before a reported
   retry time. Do not retry an entry marked `settled by D<n>` or `catch-up done, merge next`:
   finish it instead (*When the reviewer is gone for the night*, or step 5).
5. **When the reviewer answers again**, run what was missed, oldest task first, before new
   work. Commits that missed their unit review get one review of
   `git diff <last reviewed commit>...HEAD`; then the task's whole-branch review and
   adversarial review. Handle the findings as above and push the fixes to the same PR. While
   the task has other pending entries, remove only this one and stop there. After the last
   one, replace `Review pending` with the verdicts and mark the entry
   `catch-up done, merge next`. Then merge the PR as *Task steps* step 5 does (or leave it
   open and say why), mark the task `done`, remove its worktree, and only then remove the
   entry from *Reviews pending*. A resumed night that finds this mark runs no review again
   unless the merge needs one: it checks the PR's state with `gh pr view`, merges only if the
   PR is still open, and finishes the remaining steps. Each task's catch-up runs in a task
   subagent started as in *Work loop*, with the pending entry in its brief.

### When the reviewer is gone for the night

A required reviewer is the single review model, the whole rotation, or one of the models of
a deep review. It is gone for the night when one of these holds:

- the session offers no version of the model, or the account has no access to one;
- its reported retry time is more than two hours away;
- no task is left `todo`, and every retry for two hours since then has failed. Count from
  the latest dated `waiting for reviews` entry in the *Timeline* (*Work loop*), so a resumed
  night keeps its count.

A rotation is gone only when this holds for every model in it. Do not keep retrying. What to
do instead is a question you would have asked the user, so answer it with a decision entry
(*Decisions*), written before acting. Its issue names the model, the error and the reviews
it leaves undone. Weigh at least these options, each with its pros and cons for tonight's
work, choose the best one, and say why:

- **Replacement reviewer:** another offered model runs the missed reviews. It is not the
  coding model, not Codex, and not already in the same deep review; prefer a provider other
  than the coding model's.
- **Fewer reviewers:** for a deep review only, accept the verdict of the models that answered.
- **No further review:** leave the missed reviews to the user.

The replacement reviewer is the default. Choose another option only for a reason the entry
states, such as no suitable model answering. One entry covers the same reviewer for the whole
night; later tasks link to it. If the replacement stops answering, do not wait for it: add the
failure to the entry and choose again among the options left, at most one more replacement,
then no further review. Reviews it already completed stay settled.

With no further review, a missed review counts as settled, not done: list it in the PR body
as left to the user. The task finishes with its other gates, and a stand-in may run *Reviews*
point 5 to open the PR.

Then carry it out for every review that reviewer owes. Handle the findings of replacement
reviews as *Reviews* does. A reviewer that has only failed for now is not covered: its reviews
stay pending.

- **While a task is running**, whether the decision is new or from an earlier task, the task
  subagent applies it in place: the replacement runs each review as it comes due, and the task
  goes on.
- **For reviews already pending**, first mark each entry this decision covers
  `settled by D<n>`, so that a resumed night continues with the decision and does not retry
  the original reviewer. Then a task subagent runs them as in step 5 above, without its merge,
  and pushes the fixes. Remove only the entries this decision settles. While the task has other pending
  entries, it stays `done — reviews pending` and keeps its worktree and the `Review pending`
  line. For the last one, replace that line with the verdicts, mark the task
  `done — not merged`, and only then remove the entry and the worktree, so that an
  interrupted night finds the entry and repeats these steps.

Nightshift never merges a PR with a review settled this way, even when every other review is
clean, because the user did not choose this reviewer. Say in the PR body who reviewed
instead, with a copy of the decision entry, and put the PR and the missing model under
**Needs you**. If the reviewer answers again later, use it for new reviews; the settled ones
stay settled.

## Decisions

The user asked for this specifically: for every question you would have asked them, show
the issue with one or more concrete examples, what the options were, the pros and cons of
**each** option with examples where they help, which one you chose, and why.
Options you rejected need their pros listed too — the user may weigh them differently, and
they cannot do that from a bare verdict. Add how to reverse the choice, so overruling you in
the morning is cheap.

Log a decision for: anything normally gated on approval (dependencies, deleting files, CI,
schema), interpreting an ambiguous task, choosing between designs or libraries, design
tradeoffs raised in review, and deviations from the project's stated rules. Do not log
routine implementation choices that any reviewer would expect.

## Blockers

A blocker is anything that stops the task's done-check from passing.

1. Find the cause before changing anything: read the full error, reproduce it, check what
   changed. Use a debugging skill if one is available.
2. Try up to three *different* approaches — a different fix, not the same command again.
   Keep them inside the repository, its worktrees and the project's own configuration: the
   user handed over a project, not the machine, so never search their home folder, drives,
   credential stores or network settings, and never copy details about the machine into
   the log. Log each attempt and its result in the blocker entry as you go.
3. Still blocked: mark the task `blocked`, state exactly what you need from the user, and
   mark tasks that depend on it `blocked` too (pointing at this blocker). If the partial work
   is worth keeping, push it and open a draft PR titled `[blocked] <task>`. Move on to the
   next task.

Something that would cross the authority boundary is a blocker immediately — no attempts.
A tool call denied because the CLI could not ask the user, or denied by a hook, is one:
log the exact tool call as the blocker, and run no other command to get the same result. A
question you would have put to the user (`ask_user`) is not a blocker: write it up as a
decision (*Decisions*) and act on it.

## Log format

Path: `.nightshift/LOG-<YYYY-MM-DD>.md` at the repository root, dated by the night's start.
Keep the sections in this order so the morning reader sees what needs them first:

```markdown
# Nightshift log — <project> — <YYYY-MM-DD>

Status: in progress | waiting for reviews | complete
Started: <YYYY-MM-DD HH:MM ±HHMM> · Last update: <YYYY-MM-DD HH:MM> · Finished: <YYYY-MM-DD HH:MM ±HHMM>
Session: <id of the Copilot session running the night>
Host: Copilot CLI

## Morning summary
<Written last. Once complete, the Close-the-session warning first, then
`Started: <YYYY-MM-DD HH:MM ±HHMM> · Completed: <YYYY-MM-DD HH:MM ±HHMM> · Elapsed: <Xh YYm>`.
Done: N (PR links, merged or open).
Blocked: N. Decisions worth reviewing, highest stakes first, one line each with a link to
the entry. Anything left running or left behind, such as worktrees kept after a failed push.>

## Needs you
- B2 — <one line: what is needed to unblock>
- D4 — <one line: a decision you may want to overrule>

## Plan
| # | Task | Source | Done-check | Status | Reviews | Branch / PR (merged or open) |
|---|------|--------|------------|--------|---------|------------------------------|

## Decisions
### D1 — <the question, phrased as you would have asked it> (task #)
Issue: <the question, with one or more concrete examples>
| Option | Pros | Cons | Examples |
|--------|------|------|----------|
| A ... | ... | ... | ... |
| B ... | ... | ... | ... |
**Chose:** B. **Why:** <reasoning>. **To reverse:** <how>.

## Blockers
### B1 — <task> (task #)
Symptom: <error, with the key lines of output>
Cause: <what you found, or "unknown">
Attempts: 1. <approach> → <result>  2. ...  3. ...
Needs from you: <the specific thing>

## Reviews pending
- Task <#> — <review point> — <model> failed <time>: <error>. Retry after: <time or "any time">.
  Last reviewed commit: <sha>.

## Setup
<preflight results: settings, models, hook, default branch, remote and gh status, checks found, pre-existing failures>

## Suggestions
<ideas outside the task list, not acted on>

## Timeline
- <time> <event>
```

`Started` is set once, when the log is created, and `Finished` stays `—` until the status
becomes `complete`. The Morning summary's times line copies both, with dates so a night that
spans midnight reads correctly. `Started` and `Finished` carry the UTC offset (`date '+%Y-%m-%d %H:%M %z'`; in PowerShell
`Get-Date -Format 'yyyy-MM-dd HH:mm zzz'; either ±HHMM or ±HH:MM is fine`) so a daylight-saving change cannot skew the
elapsed time. Elapsed is `Finished` − `Started` with both offsets applied, so it
includes time spent `waiting for reviews`. While the night is `waiting for reviews`, write
`Completed: — (waiting for reviews)` and the elapsed time so far, marked `(so far)`. A log from before offsets
were recorded has a `Started` with none: keep it unchanged, read it at the current local
offset, and mark the elapsed time `(approx.)`.

Each `##` heading appears once: update a section in place, never append a second copy of
it. The hook appends permission-prompt lines at the end of the file, which is the
*Timeline*. Update `Last update` on every write.

## Running it

Start a Copilot CLI session in the repository with autopilot and every permission allowed,
for example `copilot --autopilot --allow-all --max-autopilot-continues 200`, and type
`/nightshift`, or `/nightshift adversarial=thorough` for a night that hardens each task
against every defect a six-model deep review finds. Start it with those flags rather than
`/allow-all` and `/autopilot` in an open session: the continuation limit is set only at
startup and defaults to five. Autopilot denies anything that would still prompt, so a tool
prompt cannot stall the night; the denied call ends as a blocker (*Blockers*). The hook's
`preToolUse` entry denies `ask_user`, so a question cannot stall it either: it becomes a
decision (*Never wait for an answer*). MCP input
and consent requests still wait for an answer (*Host facts*). The session must stay
open and the machine awake: the night lives in it. In the morning, open
`.nightshift/LOG-<date>.md` and read **Morning summary** and **Needs you** first, then close
the nightshift session and start a fresh one: it still allows every permission, and until
the log is `complete` its `agentStop` hook keeps restarting it. To end a night early, set
the log's `Status:` to `complete` or close the session; a typed "stop" is not enough,
because the hook turns the stop into another watchdog turn.
