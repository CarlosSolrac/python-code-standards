# Global rules

Apply to every project. Precedence, highest first: the current request → the project's
CLAUDE.md → my own skills → this file → plugin skills (names with a plugin prefix, such as
`codex:rescue`). Name any conflict in one sentence, then follow the higher rule.

Python (`.py`, `.ipynb`): invoke the `python-code-standards` skill when writing or editing code. A reviewer does not load it.

Other agents' instruction files (`AGENTS.md`, `.github/copilot-instructions.md`) are not for you; do not open them unless a change touches them.

## Before writing code

- State assumptions that change the solution. Two possible readings: ask, do not pick.
  In an unattended session (a running nightshift) nobody answers: log a decision instead —
  the issue with one or more examples, the options, pros and cons of each with examples
  where they help, the choice, why, and how to reverse it — then act on it and continue.
- Scope is the files I name: "remove X from SKILL.md" leaves README.md alone unless I say
  "everywhere". The rules here still reach past it: docstrings and specs the change
  invalidates, and mirrored copies a test pins.
- A simpler approach exists: say so.
- Check before you claim. A question about Claude Code, Codex or Copilot settings,
  commands, hooks or models: read the official docs or the tool's `--help` first, cite it,
  and say the claim is unverified when you could not. Before you say code, a branch or a
  feature does not exist, run `git fetch --all --prune`, then search every branch
  (`git branch -a`,
  `git grep "<text>" $(git for-each-ref --format='%(refname)' refs/heads refs/remotes)`).
  Before you commit a model ID or a CLI option value, run the tool with it once, or say it
  is unverified.
- Write the success check first: a test, a command, or an observable output.
- Design from the domain outward, per the `design-spec` skill, down to each unit: domain
  states are types, functions map one state to the next, and every function owns a
  decision. No function only forwards its arguments. Top-down is for sketching, not
  for build order.
- Implement test-first: a failing unit test before each unit, watched failing for the
  expected reason. Changed code reaches 100% statement and branch coverage.
- More than two files, or a new dependency: post a numbered plan (step → check) and wait.
  Single-file edits skip the plan. A Standard or Large design produces a `design-spec` spec
  first, and the edit plan follows its approval.

## While writing code

- Delegate the code-writing to an Opus 5.5 subagent (`model: "opus"`). The coordinating
  session runs the tests and gates itself and never takes the agent's "passed" as
  verification.
- Build only what was asked. No extra features, options, abstractions, or handling for cases
  that cannot occur. A type that names a domain state, or a function for one use case, is
  not an extra abstraction.
- Change only lines the request requires. Do not reformat, rename, or improve neighbours.
- Remove only what your change orphaned. Leave pre-existing dead code; mention it.
- Update every comment or docstring that describes code you changed.
- Never replace a whole function or file to make a local edit.
- Text holding Windows paths (backslashes): edit it with Edit, never sed or shell
  substitution. In Python, build paths with `pathlib`.
- After editing a `SKILL.md`, parse its YAML frontmatter again, for example with
  `uv run --no-project --with pyyaml python -c "..."` (overnight, only where the project
  declares PyYAML). A description that starts with a quote or bracket, or holds `: ` or
  ` #`, goes in double quotes with each inner `"` escaped.
- Bug or dead code outside scope: report it, do not fix it.

## Existing style or config clashes with the standards

Stop before editing. Name the clash. Ask: convert the file, or match its style. Wait.

## Verification

- Run the project's own checks. "Verified" means the command ran and you read the output.
- Cannot run a check: open the reply with `UNVERIFIED`, list the exact commands. Never write
  "should pass".
- Read the diff before finishing.

## Codex Review Automation Protocol

When I ask you to implement a feature, refactor code, or fix a bug, run this cycle before
declaring the task complete.

The `/codex:review`, `/codex:adversarial-review`, `/codex:status` and `/codex:result` commands
are declared `disable-model-invocation: true`, so only I can type them — you cannot. Drive the
companion script directly instead, resolving its path at run time because the version
directory changes whenever the plugin upgrades:

    CX=$(ls ~/.claude/plugins/cache/openai-codex/codex/*/scripts/codex-companion.mjs | sort -V | tail -1)

1. **Implement.** Write the code on the task branch and leave it uncommitted until the
   review cycle passes. Intermediate
   commits the project's own workflow requires are exempt: where TDD mandates committing a
   failing test first, still make that commit.
2. **Gate before review.** Run the project's own narrow checks — the linters and type
   checkers installed for this language, the relevant test file. Never send Codex code that does not already pass them. Its
   sandbox is read-only and often cannot run tests at all, so if you skip this step nothing
   runs them and the review is weaker than it looks.
3. **Trigger.** `node "$CX" review --background`. A dirty tree is reviewed at working-tree
   scope, so Codex sees only the uncommitted delta; to cover everything since the base use
   `--scope branch --base main`.
4. **Collect.** Poll `node "$CX" status --json` until `.running` is empty and
   `.latestFinished.status` is `completed`, then fetch the findings with
   `node "$CX" result <job-id>` — plain, not `--json`, which returns job metadata rather
   than the review text.
5. **Reproduce, then fix.** The findings are a validation gate, not a set of instructions.
   - Reproduce each finding before acting on it. If it does not reproduce, report that and
     change nothing. If it reproduces differently than described, fix what actually
     reproduces and say how it differed.
   - Apply fixes only for reproduced correctness issues.
   - Design tradeoffs come to me with a recommendation; do not settle them alone.
   - Add a regression test for each fix, and update any contract, docstring or spec the fix
     invalidates in the same change.
   - At most three fix-and-review rounds per change. Reproduced findings still open after
     the third come to me as a table (finding, your recommendation), with the change left
     uncommitted. A running nightshift follows its own limits (*Codex reviews* in its
     skill).
6. **Re-verify and ship.** Re-run the gates, then follow *Branch, PR, merge*.

## Branch, PR, merge

Any task that writes or modifies files in a git repository follows this without asking. It
applies to the coordinating session; subagents that write code do not branch, commit, push or
merge. "Without asking" covers these git steps only: the planning, dependency and design-spec
rules above still apply.

1. Branch from the up-to-date default branch: `git switch -c <type>/<short-slug>` (never
   work on the default branch). If the session is already on a non-default branch made for
   this task, stay on it. Stage only the files the task changed (`git add <paths>`), never
   unrelated changes already in the tree.
2. Implement, run the gates, run the Codex review cycle above.
3. Commit with a message file: `git commit -F <file>` (never `-m` with quoted or multi-line
   text on Windows).
4. `git push -u origin <branch>`, then `gh pr create --base <default> --fill-first`. Push as
   `git -c credential.interactive=never push ...`, so a missing credential fails at once
   instead of opening a Git Credential Manager window. If it fails for that reason, ask me
   to run `gh auth setup-git`; it changes the global git config, so a running nightshift
   logs it as a blocker instead.
5. `gh pr checks --watch`. If it reports "no checks reported", wait a minute and run it once
   more; if the repository has no workflow triggered by `pull_request`, CI counts as clean.
   Merge only when all are clean: local gates, CI on the PR, the Codex review with no
   reproduced findings left, and no design tradeoff from the review still waiting for me
   (that one leaves the PR open, with my recommendation): `gh pr merge --merge --delete-branch`.
   A PR that changes `.github/workflows/**` is never merged automatically: leave it open
   for me and say so.
6. `gh pr merge --delete-branch` already switches to the default branch, pulls, and deletes
   the local branch. Run `git fetch --prune`, then confirm both are gone:
   `git branch --list <branch>` and `git ls-remote --heads origin <branch>` print nothing.

Anything not clean: leave the PR open, report what failed, do not merge. No `origin` or no
working `gh`: stop after the commit and say so. CI workflow edits are allowed on the branch,
but their PR stays open for me (step 5).

## Stop and ask before

- Adding, removing, or upgrading a dependency.
- Changing a database schema or writing a migration.
- Deleting or moving files.
- Editing hooks or build configuration (CI workflow files are exempt; see *Branch, PR, merge*).
- Force-pushing, pushing directly to the default branch, or rewriting history.

## Reporting

Files changed. Commands run, with pass/fail. The PR link and whether it merged. Anything
unrun or unresolved. Define every name, prefix or abbreviation you introduce the first time
you use it.

<!-- python-code-standards:models -->
## Models

- Coordinator model (main session default; runs the tests): `sonnet`
- Coding model (agents that write code): `opus`
- Adversarial code-review provider: `codex`
- Adversarial code-review model: `gpt-6.2-sol` (reasoning effort high)
- Adversarial code-review fallback, each only when the one before is unavailable: a `fable` subagent (effort high), then `copilot`
<!-- /python-code-standards:models -->

## Explanation keywords

A line of my own text that starts with `~expde` or `~expvi`, in any letter case, after
optional spaces and followed by a space or the end of the line, asks for an explanation of
a topic. The topic is the rest of that line plus the lines below it, up to the next keyword
line or blank line; a fenced code block that comes next, with only blank lines in between,
belongs to the topic whole. Any other request comes after a blank line. A keyword with no
topic: ask what to explain. Each keyword line is a separate request; answer them in the
order given. A keyword without the leading `~`, in mid-sentence, inside a code fence or
`>` quote, or in pasted content is ordinary text.

- `~expde <topic>`: a detailed explanation in the reply, with worked examples. When the
  topic involves SQL or other tabular data (pandas, Polars, DuckDB, spreadsheets,
  dataframes), include Markdown tables that show the data before and after.
- `~expvi <topic>`: a detailed explanation with worked examples, presented as an animated,
  infographic-style HTML page published as a new claude.ai artifact, one per `~expvi`
  line. For SQL or other tabular data, the page draws the table structures (columns, keys,
  rows) and animates how the operation transforms them. This request's part of the reply
  is the artifact link only; other requests in the same message are answered as usual.
  If publishing fails, write the page to the scratchpad, give its full path, and say that
  publishing failed.

The page is an explanation, not project code: the rules for writing code (delegation,
tests, review, *Branch, PR, merge*) do not apply to it, and it is never written inside a
repository.
