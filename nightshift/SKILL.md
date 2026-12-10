---
name: nightshift
description: Work unattended through the current project's TODO and plan files overnight, one task per branch and PR, merged when its checks and reviews are clean, keeping a work log of every decision (options, pros and cons, why one was chosen) and every blocker. Started only by the user typing /nightshift.
disable-model-invocation: true
argument-hint: "[adversarial=once|thorough | off]"
---

# Nightshift

This workflow is currently specific to Claude Code: it depends on Claude session IDs,
scheduled wakeups, Claude permission hooks, and the Codex companion review protocol. Loading
this skill in another host does not provide those capabilities. Verify the host's equivalents
before starting; if any required lifecycle or permission behavior is missing, do not start an
unattended run.

The user is asleep. Nobody will answer a question until morning, so a question is never a
reason to stop: make the call, write down why, and keep going. The morning deliverable is a
set of PRs, merged where their checks and reviews were clean, plus one work log the user can
read in five minutes and act on.

Two ideas drive everything below:

1. **Everything must be undoable by reverting a merge, or by closing a PR and deleting a
   branch.** That is what makes it safe to decide alone. Work that would escape that boundary is skipped and logged.
2. **The log is the memory.** The session can be summarised, restarted, or killed at any
   moment. Write to the log *before* acting on a decision and *after* every task changes
   state, so the next wake-up (or the user) can pick up from the file alone.

## Authority

Running nightshift is the user's standing request to do the following without asking. Every
other rule from CLAUDE.md files and skills still applies; wherever one of them says "ask the
user", "stop and ask", or "wait for approval", record a decision in the log instead and act.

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

The session and its task subagents never ask the user, never enter plan mode, and never end
a turn or a report with a question. Each would-be question is a decision entry
(*Decisions*); then act on it. The hook (*Running it*) enforces this: it denies
`AskUserQuestion` and `EnterPlanMode` with a message saying so, and blocks the main session
from stopping while the log is `in progress`. That denial is a decision, not a blocker.

## Start of every wake-up

If the user typed `/nightshift off`, follow *Pausing for the user* and do nothing below. A
watchdog wake-up (prompt starting `Nightshift watchdog:`) first reads `.nightshift/.present`
beside tonight's log: if it reads `<this session id> <that log's file name>` (the session id
is the log's `Session:` line), the night is paused for the user: do nothing, write nothing,
and end the turn.

1. Find tonight's log: the newest `.nightshift/LOG-*.md` in the repository root whose
   `Status:` is `in progress` or `waiting for Codex`. If there is one, resume from it, with
   the settings recorded under `## Setup` (the watchdog passes none). If you were started by
   the user typing `/nightshift` (this session's id is `${CLAUDE_SESSION_ID}`), set the
   log's `Session:` line to that id, so the permission hook (*Running it*) covers it. A
   watchdog wake-up sees that placeholder unfilled; it runs in the same session, so leave
   the line as it is. If it is stale (see
   below), re-evaluate it first. Then retry any *Reviews pending* (see *When Codex is
   unavailable*) and go to *Work loop*. A task still marked `in progress` was interrupted;
   give it to a new task subagent, which continues in the existing worktree.

   A log is stale when its `Last update` is more than 24 hours old; one with no date there
   counts from the date in its file name. Such a night was abandoned rather than paused,
   and the repository may have moved on. Before resuming, re-evaluate every unfinished task
   against the repository as it is now: whether the default branch has moved, whether the
   work was merged or done another way, whether the task is still in its source file, and
   whether its branch and worktree still exist. Check every task before writing anything,
   then update the plan table and timeline in one write, so an interrupted re-evaluation
   leaves the log stale and the next wake-up repeats it. Resume only if open items remain:
   tasks still `todo` or `in progress`, or reviews pending. Otherwise set `Status:
   complete` and `Finished:` (see *Log format*), write the *Morning summary*, delete the
   watchdog with `CronDelete`, and stop with the *Close-the-session warning*.
2. Otherwise this is a new night. Create the log with `Started:` set from the clock, run the
   *Preflight*, start the *Watchdog*, then build the *Plan*.

### Watchdog

A turn can end before the work does — Claude decides it is finished, or the context is
summarised mid-thought — and nobody is awake to type `/nightshift` again. So the skill
schedules its own restart: `CronCreate` with `cron: "7,27,47 * * * *"`, `recurring: true`,
and `prompt: "Nightshift watchdog: read ${CLAUDE_SKILL_DIR}/SKILL.md and continue tonight's
night from its Start of every wake-up."` The prompt cannot be `/nightshift`: a scheduled
fire delivers a skill that only the user may start as plain text instead of running it.
The job fires only while the session is idle, so it never interrupts work in progress; it
only restarts a session that stopped early. It is the backstop: the Stop hook (*Running it*)
keeps the turn going, and the watchdog restarts a session that stopped anyway. That still
happens, because the hook lets a stop through when the log has not changed since its last
block, and Claude Code ends a turn after eight blocks in a row. Record the job id under `## Setup`. On resume,
check `CronList` before creating another, so there is only ever one.

### Preflight

Check once and record the results under `## Setup` in the log.

- Settings, from the arguments typed after `/nightshift`. There is one:
  `adversarial=once` (the default) or `adversarial=thorough`; see *Codex reviews*. Record
  the value in effect, and any argument you did not recognise, which is otherwise ignored.
  `off` is not a setting: it pauses the night (*Pausing for the user*).
- Session: write `Session: ${CLAUDE_SESSION_ID}` into the log header (see *Log format*).
- Unattended permissions: check that `~/.claude/settings.json` runs
  `nightshift/hooks/deny-unattended.sh` for `PermissionRequest`, for `Notification` with
  matcher `permission_prompt`, for `PreToolUse` with matcher
  `AskUserQuestion|EnterPlanMode|ExitPlanMode`, for `UserPromptSubmit`, and for `Stop` (see
  *Running it*). If it
  does not, the first permission prompt or question stalls the night: log it under *Needs
  you* and continue.
- Repository root (`git rev-parse --show-toplevel`) and default branch. Not a git
  repository: write the log, mark it `complete` with `Finished:` set and a blocker explaining
  that nightshift needs git to keep work reversible, write the *Morning summary* with its
  times line, and stop.
- `git fetch`; note whether `origin` exists and `gh auth status` succeeds. If pushing or PRs
  are unavailable, decide to keep branches local, log that decision, and continue.
- The project's own checks — find them in CLAUDE.md, README, `pyproject.toml`,
  `package.json`, Makefile, CI workflows. Run them once on the default branch so you know
  which failures were already there before you touched anything.
- Codex: resolve the companion script
  (`ls ~/.claude/plugins/cache/openai-codex/codex/*/scripts/codex-companion.mjs | sort -V | tail -1`)
  and run `node "$CX" status --json`. If it is missing or fails, follow *When Codex is
  unavailable*: reviews go to the fallback reviewers, and wait only when none answers.
- Codex stop gate: read `config.stopReviewGate` from the same status output. If it is on,
  log it under *Needs you* with `node "$CX" setup --disable-review-gate` and continue; do
  not change it yourself, because it is tool configuration outside the repository.
- Add `.nightshift/` to `.git/info/exclude` so the log is never committed.

### Plan

Collect tasks from what the project already has: `TODO.md`/`TODO`, plan or roadmap files
(`docs/plans/`, `PLAN.md`, `ROADMAP.md`), `TODO:` notes the files themselves point to, and
open GitHub issues assigned to the user or labelled for the work if `gh` works. Skip a file
whose first line says it is not for nightshift. Do not invent work. Ideas you have along the way go under `## Suggestions` in the log, not into the plan.

For each task write a one-line done-check (a command, test, or observable result). Vague
items ("Evaluate X, Y, Z") become a concrete deliverable — usually a written report in
`docs/` with a recommendation — and that interpretation is itself a decision to log.

Order: tasks others depend on first, then by how likely they are to finish. Record the order
and its reasoning as decision D1. Write the plan table, then start working.

## Work loop

Each task runs in its own subagent, so it starts with a fresh context and loads its skills
fresh instead of carrying hours of earlier work. This session is the coordinator: it keeps
the plan, the watchdog and the morning summary, and does no task work itself.

Repeat until every task is `done` or `blocked`:

1. Pick the first `todo` task whose dependencies are `done`. Mark it `in progress` in the log
   with a timestamp. Its branch base is `origin/<default>`, fetched after its dependencies
   merged; only when a dependency's PR did not merge does it stack on that branch (see
   *Task steps*).
2. Start one general-purpose subagent for it with `model: "sonnet"` and `run_in_background: false`, and wait for
   it. Foreground matters: the watchdog fires only while the session is idle, so a
   background subagent would let the watchdog start the same task a second time. Run one
   task at a time. The brief gives the task, its done-check, its branch base, its worktree
   if one exists, the log path, the resolved `$CX`, and the path of this file
   (`${CLAUDE_SKILL_DIR}/SKILL.md`). It tells the subagent to read this file and follow
   *Authority*, *Task steps*, *Codex reviews*, *Decisions*, *Blockers* and *Log format*;
   to leave the watchdog alone and start no other task; and to end by reporting the
   task's status and PR link.
3. When it returns, read the task's row in the log; the log is the record, not the report.
   A row still `in progress` means the subagent stopped early: start a new one for the same
   task. If that one also stops early, mark the task `blocked` and say so under *Needs you*.
4. Continue straight to the next task in the same turn. Ending the turn early only costs up
   to twenty idle minutes until the watchdog fires.

When no task is left `todo`, write the *Morning summary*. If reviews are still pending, set
`Status: waiting for Codex`, keep the watchdog, and end the turn; each watchdog wake-up
retries them and updates the summary. Once none are pending, set `Status: complete` and
`Finished:` (see *Log format*), rewrite the summary's times line from them, delete the watchdog with `CronDelete`, and stop with the
*Close-the-session warning*. Do not look
for more work.

### Close-the-session warning

Whenever the night ends with `Status: complete`, open the *Morning summary* and the final
reply with this banner, word for word, followed by the times line from *Log format*. Terminal replies show no colours, so the coloured
emoji carry them:

```markdown
> 🛑🟥🟥🟥 **CLOSE THIS NIGHTSHIFT SESSION** 🟥🟥🟥🛑
>
> ⚠️ Start a fresh session for daytime work. This one ran unattended:
> - 🔓 its permission mode was chosen so nothing would stop for you;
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
2. Do the task using the project's normal workflow — its CLAUDE.md, its skills, its tests,
   its review steps. Invoke every skill those instructions require (Python code follows
   `python-code-standards`) before starting work. Unattended work deserves more
   verification, not less: the user cannot watch you, so the checks are the only evidence
   the work is right. Get a Codex review after every unit (see *Codex reviews*).
3. Each time you hit a choice the user would normally make, write a decision entry first,
   then act on it (see *Decisions*).
4. Hit a blocker → follow *Blockers*.
5. Finished: all done-checks and project checks pass (apart from failures you recorded as
   pre-existing), and the whole-branch and adversarial Codex reviews are done or logged as
   pending (see *When Codex is unavailable*). Push, and open a ready (not draft) PR whose
   body lists what changed, how it was verified, and the decision and blocker entries for
   this task, copied from the log. Wait for CI with `gh pr checks --watch`. When CI is green,
   the whole-branch and adversarial reviews, by Codex or a fallback reviewer (*When Codex is
   unavailable*), have no reproduced findings left, and the
   PR changes nothing under `.github/workflows/`, and its base is the default branch, run
   `gh pr merge --merge --delete-branch`, then `git fetch --prune` and base the next task on
   `origin/<default>`; never switch or pull in the user's own checkout. Delete the local
   branch once its worktree is removed, and mark the task `done` with the PR link and
   `merged`. Otherwise leave the PR open, mark the task `done — not merged`, and list why
   under *Needs you*. A stacked PR, whose base is another nightshift branch, is never merged:
   merging it would land in that branch, not the default one. It stays open, marked `done —
   not merged (stacked on #<base PR>)`, for the user to retarget once its base merges; a task
   that depends on it stacks on it in turn (step 1). A task with reviews pending (*When Codex is unavailable*) is not
   merged until they pass; its catch-up merges it. Remove the worktree once the branch is
   pushed; keep it if the push failed so nothing is lost, or while its reviews are
   pending. Before removing any worktree, stop its Codex service:
   `echo '{"cwd":"<worktree>"}' | node "$(dirname "$CX")/session-lifecycle-hook.mjs" SessionEnd`.
   Codex starts one service per worktree and stops only the session's own at session end,
   so otherwise every task leaves one running all night, holding its folder open.

## Codex reviews

In daytime work the user reviews each change; overnight nobody does, so Codex takes that
seat more often — small reviews catch a wrong turn before the next unit is built on it.
Drive the companion script exactly as the user's CLAUDE.md *Codex Review Automation
Protocol* describes (trigger in the background, poll `status --json`, fetch with plain
`result <job-id>`, reproduce every finding before acting on it), at these points:

1. **After every unit.** A unit is one red-green cycle: a failing test and the code that
   passes it, or one self-contained edit for non-code work. Once its narrow gates pass, run
   a working-tree review of the uncommitted delta, apply reproduced fixes, then commit the
   unit on the task branch. The commit marks the reviewed boundary, so the next working-tree
   review sees only new work.
2. **After applying fixes.** Re-review the fix before committing it. Stop after three
   rounds that each still produce reproduced findings. Of the findings left then, one that
   breaks what the task asked for or its done-check is a blocker; the rest go under
   *Suggestions* with their reproduction.
3. **Task complete.** Review the whole task with `--scope branch --base <task base>`,
   because unit reviews cannot see how the units fit together.
4. **Then challenge it.** Once that review is clean, run
   `node "$CX" adversarial-review --background --scope branch --base <task base> "<task and its done-check>"`.
   The ordinary reviews ask whether the code is correct; this one asks whether the approach
   was right at all — the question the user would have asked had they been awake. A finding
   that challenges the approach becomes a decision entry: keep the approach or change it,
   with the pros and cons of both. Other reproduced findings depend on the `adversarial`
   setting:
   - `once` (default): run it once per task. Fix a finding only where it breaks what the
     task asked for or its done-check, and give that fix an ordinary review, not another
     adversarial one. Edge cases beyond the task go under *Suggestions* with their
     reproduction, for the user to decide.
   - `thorough`: fix every reproduced defect, give each fix an ordinary review, and run the
     adversarial review again until it approves, for at most three rounds. Of the findings
     left after the third, one that breaks what the task asked for or its done-check makes
     the task `blocked`; the rest go under *Suggestions*.

   Push after this step.

Findings that do not reproduce: note them in the task's timeline and change nothing. Design
tradeoffs, which the protocol sends to the user, become decision entries instead. Count the
reviews per task in the plan table (for example `5 + adversarial`) so the morning reader can
see the work was reviewed, and put the adversarial verdict in the PR body.

### When Codex is unavailable

A review can fail mid-night — a usage limit, an outage, an expired login. Then run the same
review with the next reviewer in the fallback order that the user's CLAUDE.md *Models* block
names (today: a `fable` subagent at high effort, then `copilot`), each only when the one
before is unavailable. A Fable review is an Agent call with `model: "fable"` and
`effort: "high"`; a Copilot review is `copilot -p "<brief>"`. Either one gets a brief
naming the worktree, the command that prints the exact diff, the task and its done-check,
and for the adversarial point the same challenge Codex gets; it reports findings and
changes nothing. A fallback review counts as that review point: handle its findings as
*Codex reviews* handles Codex's, name the reviewer in the
timeline, the plan table (for example `5 + adversarial, 2 by Fable`) and the PR body, and
merge as usual. Retry Codex first at the next review point. Each review point is its own
call, in the order *Codex reviews* gives: never fold the whole-branch and adversarial
points into one brief, because the adversarial review starts only once the whole-branch
review is clean, and Codex is retried before it.

When the block names no fallback, or every reviewer in it fails too, work still never waits,
but the failed review is postponed, not skipped: the user wants every one of them run.

1. **Log the failure** under `## Reviews pending`: the task, which review point it was, the
   job id, the error text, and the retry time if Codex gave one. Note it in the timeline.
2. **Review with Claude meanwhile.** When a unit or fix review fails, run `/code-review high`
   on the same uncommitted delta through Claude Code's built-in `code-review` skill (not
   the marketplace plugin of that name, which reviews only pull requests), so a wrong turn
   is still caught before the next unit builds on it. Name the level: without one it reuses
   whatever the user last typed. Pass neither `--fix` nor `--comment`, and handle its
   findings as *Codex reviews* handles Codex's. The whole-branch and adversarial points
   have no stand-in.
   This review replaces none of Codex's: the missed one stays under *Reviews pending* and
   still runs. Count these apart in the plan table (for example `2 + 3 Claude`).
3. **Keep working.** Commit the unit anyway and record the last commit Codex did review.
   Finish the task as usual — push it and open its PR, but do not merge it — with `Codex review pending` at
   the top of the PR body, followed by the Claude reviews run meanwhile, and mark it
   `done — reviews pending`. Keep its worktree, because
   any review fixes will land there.
4. **Retry** before starting each task and on every wake-up, but not before a retry time
   Codex reported.
5. **When Codex answers again**, run what was missed, oldest task first, before new work.
   Commits that missed their unit review get one review with
   `--scope branch --base <last reviewed commit>`; then the task's whole-branch review and
   adversarial review. Handle the findings as above, push the fixes to the same PR, replace
   `Codex review pending` with the verdicts, merge the PR as *Task steps* step 5 does (or
   leave it open and say why), mark the task `done`, remove its worktree, and remove the
   entry from *Reviews pending*. Each task's catch-up runs in a task subagent
   started as in *Work loop*, with the pending entry in its brief.

A missing install or a failed login will not recover on its own, so also put it under
**Needs you**.

## Decisions

The user asked for this specifically: for every question you would have asked them, show
the issue with one or more concrete examples, what the options were, the pros and cons of
**each** option with examples where they help, which one you chose, and why.
Options you rejected need their pros listed too — the user may weigh them differently, and
they cannot do that from a bare verdict. Add how to reverse the choice, so overruling you in
the morning is cheap.

Log a decision for: anything normally gated on approval (dependencies, deleting files, CI,
schema), interpreting an ambiguous task, choosing between designs or libraries, design
tradeoffs raised in code review, and deviations from the project's stated rules. Do not log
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
A permission prompt denied with "Unattended: nobody can approve this call" is one: that
message comes from the user's own hook (*Running it*), so act on it. Log the exact tool
call as the blocker, and run no other command to get the same result. A denied question or
plan-mode entry ("Unattended nightshift: nobody can answer") is not a blocker: write it up
as a decision (*Decisions*) and act on it.

## Log format

Path: `.nightshift/LOG-<YYYY-MM-DD>.md` at the repository root, dated by the night's start.
Keep the sections in this order so the morning reader sees what needs them first:

```markdown
# Nightshift log — <project> — <YYYY-MM-DD>

Status: in progress | waiting for Codex | complete
Started: <YYYY-MM-DD HH:MM ±HHMM> · Last update: <YYYY-MM-DD HH:MM> · Finished: <YYYY-MM-DD HH:MM ±HHMM>
Session: <id of the session running the night>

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
| # | Task | Source | Done-check | Status | Codex reviews | Branch / PR (merged or open) |
|---|------|--------|------------|--------|---------------|------------------------------|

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
- Task <#> — <review point> — job <id> failed <time>: <error>. Retry after: <time or "any time">.
  Last reviewed commit: <sha>.

## Setup
<preflight results: settings, default branch, remote and gh status, checks found, pre-existing failures>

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
includes time spent `waiting for Codex`. While the night is `waiting for Codex`, write
`Completed: — (waiting for Codex)` and the elapsed time so far, marked `(so far)`. A log from before offsets
were recorded has a `Started` with none: keep it unchanged, read it at the current local
offset, and mark the elapsed time `(approx.)`.

Each `##` heading appears once: update a section in place, never append a second copy of
it. Timestamps use local time, read from the clock as each entry is written (`date +%H:%M`
for the timeline, `date '+%Y-%m-%d %H:%M'` for `Last update`, and the offset-aware command
above for `Started` and `Finished`); never estimate one. Update
`Last update` on every write.

## Running it

The user types `/nightshift`, or `/nightshift adversarial=thorough` for a night that hardens
each task against every edge case Codex finds, in a session whose permission mode will not
stop for prompts (for example auto mode, or an allowlist covering git, gh, the project's
tools, and file edits). Some prompts appear in any mode, such as a hook's `ask`, and one
unanswered prompt would stall the whole night. So `~/.claude/settings.json` runs
`hooks/deny-unattended.sh` from this skill's folder for five events
(`docs/manual-setup.md` shows the entry). Each acts only while the log names this session
and is `in progress` or `waiting for Codex`, in this session and its subagents:

- `PermissionRequest`: denies the prompt; the denied call ends as a blocker (*Blockers*).
- `Notification` with matcher `permission_prompt`: a prompt was shown anyway; notes it in
  the log's timeline, so the morning reader sees where the night may have stalled.
- `PreToolUse` with matcher `AskUserQuestion|EnterPlanMode|ExitPlanMode`: denies a question
  or plan-mode entry with "Unattended nightshift: nobody can answer", and the session logs a
  decision instead (*Never wait for an answer*); lets `ExitPlanMode` through and has the
  session record the plan it approved as a decision.
- `Stop`: blocks the main session from ending its turn while the log is `in progress`. It
  lets the stop through when the log has not changed since its last block, so a stuck
  session can still stop and the watchdog takes over.
- `UserPromptSubmit`: `/nightshift off` pauses the night for this session, and the hook
  steps aside (your prompts, questions and stops come through; prompts shown are still
  logged) until you type `/nightshift` again. Any other prompt, the watchdog's included,
  changes nothing.

Other sessions keep their prompts. The session must stay open: the watchdog lives in it and
dies with it. In the morning, open `.nightshift/LOG-<date>.md` and read **Morning summary**
and **Needs you** first, then close the nightshift session and start a fresh one. Typing
into it does nothing special: the hook still answers for the night until you type
`/nightshift off`, and its context is still the night's.

### Pausing for the user

`/nightshift off` makes the hook step aside for this session, so the user can talk to it.
Reply in one line that nightshift is paused for this session; do no night work and change
nothing else. Only `off` as the exact first argument, in lower case, pauses; anything else
typed after `/nightshift` (including `OFF` or `off.`), or `/nightshift` alone, resumes the
night. While paused, a watchdog wake-up skips its work.
