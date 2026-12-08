#!/usr/bin/env bash
# Tests deny-unattended.sh against throwaway repositories: it acts only for a session that a
# running log in one of the repository's worktrees names, and stays silent for every other case.
set -u
# A fixed identity, so the commits below succeed where git has none configured (CI runners);
# without them the worktrees are never created and the worktree cases pass vacuously.
export GIT_AUTHOR_NAME='Nightshift Test' GIT_AUTHOR_EMAIL='nightshift@example.invalid'
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
hook="$(cd "$(dirname "$0")" && pwd)/deny-unattended.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
git -C "$repo" init -q
mkdir -p "$repo/.nightshift" "$repo/sub"
failures=0

write_log() {  # write_log <file> <status> <session>
	printf '# Nightshift log\n\nStatus: %s\nSession: %s\n\n## Timeline\n- 01:00 start\n' \
		"$2" "$3" >"$repo/.nightshift/$1"
}

run() {  # run <dir> <event> <session>: print the hook's stdout
	printf '{"session_id":"%s","hook_event_name":"%s","cwd":"%s"}' "$3" "$2" "$1" |
		(cd "$1" && bash "$hook")
}

expect() {  # expect <name> <actual> <expected substring, or empty for no output>
	if { [ -z "$3" ] && [ -z "$2" ]; } || { [ -n "$3" ] && [[ $2 == *"$3"* ]]; }; then
		echo "ok   $1"
	else
		echo "FAIL $1: got '$2'"
		failures=$((failures + 1))
	fi
}

deny='"behavior":"deny"'
write_log LOG-2026-10-16.md "in progress" old-session
write_log LOG-2026-10-17.md "in progress" night-session
expect "denies the night's session" "$(run "$repo" PermissionRequest night-session)" "$deny"
expect "denies from a subdirectory" "$(run "$repo/sub" PermissionRequest night-session)" "$deny"
expect "passes another session" "$(run "$repo" PermissionRequest day-session)" ""
expect "denies for an older active log naming the session" \
	"$(run "$repo" PermissionRequest old-session)" "$deny"
expect "passes an empty session id" "$(run "$repo" PermissionRequest '')" ""

git -C "$repo" commit -q --allow-empty -m base
git -C "$repo" worktree add -q "$repo.wt" 2>/dev/null
expect "denies from a task worktree" "$(run "$repo.wt" PermissionRequest night-session)" "$deny"
mkdir -p "$repo.wt/.nightshift"
mv "$repo/.nightshift/LOG-2026-10-17.md" "$repo.wt/.nightshift/"
expect "denies for a night started in a linked worktree" \
	"$(run "$repo.wt" PermissionRequest night-session)" "$deny"
git -C "$repo" worktree add -q "$repo.task" 2>/dev/null
expect "denies from a task worktree beside the linked one that started the night" \
	"$(run "$repo.task" PermissionRequest night-session)" "$deny"
git -C "$repo" worktree remove "$repo.task"
write_log LOG-2026-10-18.md "in progress" other-night
expect "denies while another worktree runs a newer night" \
	"$(run "$repo.wt" PermissionRequest night-session)" "$deny"
rm "$repo/.nightshift/LOG-2026-10-18.md"
mv "$repo.wt/.nightshift/LOG-2026-10-17.md" "$repo/.nightshift/"
git -C "$repo" worktree remove --force "$repo.wt"

sep=$(mktemp -d)
git init -q --separate-git-dir "$sep.git" "$sep"
mkdir -p "$sep/.nightshift"
cp "$repo/.nightshift/LOG-2026-10-17.md" "$sep/.nightshift/"
expect "denies in a repository with a separate git dir" \
	"$(run "$sep" PermissionRequest night-session)" "$deny"
git -C "$sep" commit -q --allow-empty -m base
git -C "$sep" worktree add -q "$sep.task" 2>/dev/null
expect "denies from a task worktree of a separate-git-dir checkout" \
	"$(CLAUDE_PROJECT_DIR=$sep run "$sep.task" PermissionRequest night-session)" "$deny"
rm -rf "$sep" "$sep.git" "$sep.task"

write_log LOG-2026-10-17.md "waiting for Codex" night-session
expect "denies while waiting for Codex" "$(run "$repo" PermissionRequest night-session)" "$deny"

write_log LOG-2026-10-17.md "complete" night-session
expect "passes once complete" "$(run "$repo" PermissionRequest night-session)" ""

write_log LOG-2026-10-16.md "in progress" night-session
expect "denies for a resumed older log beside a newer complete one" \
	"$(run "$repo" PermissionRequest night-session)" "$deny"
write_log LOG-2026-10-16.md "complete" old-session

write_log LOG-2026-10-17.md "in progress" night-session
run "$repo" Notification night-session >/dev/null
expect "notification adds a timeline line" "$(tail -1 "$repo/.nightshift/LOG-2026-10-17.md")" \
	"Permission prompt shown"
run "$repo" Notification day-session >/dev/null
expect "notification ignores another session" \
	"$(grep -c 'Permission prompt shown' "$repo/.nightshift/LOG-2026-10-17.md")" "1"

tool() {  # tool <dir> <event> <session> <tool name>: print the hook's stdout
	printf '{"session_id":"%s","hook_event_name":"%s","tool_name":"%s","cwd":"%s"}' "$3" "$2" "$4" "$1" |
		(cd "$1" && bash "$hook")
}

stop() {  # stop <dir> <session>: print the hook's stdout for a Stop event
	printf '{"session_id":"%s","hook_event_name":"Stop","stop_hook_active":false,"cwd":"%s"}' "$2" "$1" |
		(cd "$1" && bash "$hook")
}

decision='Write a decision entry'
blocker='as a blocker'
write_log LOG-2026-10-17.md "in progress" night-session
pre_ask=$(tool "$repo" PreToolUse night-session AskUserQuestion)
expect "PreToolUse denies a question" "$pre_ask" '"permissionDecision":"deny"'
expect "a denied question becomes a decision" "$pre_ask" "$decision"
expect "a denied question is not a blocker" "$([[ $pre_ask == *"$blocker"* ]] && echo blocker)" ""
perm_ask=$(tool "$repo" PermissionRequest night-session AskUserQuestion)
expect "PermissionRequest denies a question" "$perm_ask" "$deny"
expect "PermissionRequest makes a question a decision" "$perm_ask" "$decision"
expect "PreToolUse allows leaving plan mode" \
	"$(tool "$repo" PreToolUse night-session ExitPlanMode)" '"permissionDecision":"allow"'
expect "PermissionRequest allows leaving plan mode" \
	"$(tool "$repo" PermissionRequest night-session ExitPlanMode)" '"behavior":"allow"'
pre_plan=$(tool "$repo" PreToolUse night-session EnterPlanMode)
expect "PreToolUse keeps the night out of plan mode" "$pre_plan" '"permissionDecision":"deny"'
expect "entering plan mode becomes a decision" "$pre_plan" "$decision"
expect "PreToolUse passes another session entering plan mode" \
	"$(tool "$repo" PreToolUse day-session EnterPlanMode)" ""
expect "PermissionRequest still blocks other tools" \
	"$(tool "$repo" PermissionRequest night-session Bash)" "$blocker"
expect "PreToolUse passes other tools" "$(tool "$repo" PreToolUse night-session Bash)" ""
expect "an unknown event prints nothing" "$(tool "$repo" SubagentStop night-session Bash)" ""
expect "PreToolUse passes another session's question" \
	"$(tool "$repo" PreToolUse day-session AskUserQuestion)" ""
expect "PreToolUse passes another session's plan" \
	"$(tool "$repo" PreToolUse day-session ExitPlanMode)" ""

expect "Stop is blocked while the night runs" "$(stop "$repo" night-session)" '"decision":"block"'
expect "Stop passes once nothing changed since the last block" "$(stop "$repo" night-session)" ""
expect "an allowed stop adds a timeline line" "$(tail -1 "$repo/.nightshift/LOG-2026-10-17.md")" \
	"stopped twice without progress"
expect "Stop keeps passing while nothing changes" "$(stop "$repo" night-session)" ""
printf -- '- 02:00 task 2 started\n' >>"$repo/.nightshift/LOG-2026-10-17.md"
expect "Stop is blocked again after progress" "$(stop "$repo" night-session)" '"decision":"block"'
expect "Stop passes another session" "$(stop "$repo" day-session)" ""
write_log LOG-2026-10-17.md "waiting for Codex" night-session
expect "Stop passes while waiting for Codex" "$(stop "$repo" night-session)" ""
expect "a question is still a decision while waiting for Codex" \
	"$(tool "$repo" PreToolUse night-session AskUserQuestion)" "$decision"
write_log LOG-2026-10-17.md "complete" night-session
expect "Stop passes once complete" "$(stop "$repo" night-session)" ""
expect "PreToolUse passes a question once complete" \
	"$(tool "$repo" PreToolUse night-session AskUserQuestion)" ""
write_log LOG-2026-10-17.md "in progress" night-session

prompt() {  # prompt <dir> <session> <text>: print the hook's stdout for a UserPromptSubmit event
	printf '{"session_id":"%s","hook_event_name":"UserPromptSubmit","prompt":"%s","cwd":"%s"}' "$2" "$3" "$1" |
		(cd "$1" && bash "$hook")
}

progress() {  # progress <log file>: append a timeline line, so the next Stop is blocked again
	printf -- '- 02:30 step %s\n' "$RANDOM$RANDOM" >>"$repo/.nightshift/$1"
}

marked() {  # marked: print the marker's content, or nothing when there is none
	cat "$present" 2>/dev/null
}

block='"decision":"block"'
present=$repo/.nightshift/.present
for text in 'good morning' '<task-notification>done</task-notification>' \
	'Nightshift watchdog: check the night'; do
	expect "'$text' prints nothing" "$(prompt "$repo" night-session "$text")" ""
	expect "'$text' marks nobody present" "$(marked)" ""
	progress LOG-2026-10-17.md
	expect "Stop is blocked after '$text'" "$(stop "$repo" night-session)" "$block"
done
expect "/nightshift offline prints nothing" "$(prompt "$repo" night-session '/nightshift offline')" ""
expect "/nightshift offline is not off" "$(marked)" ""
prompt "$repo" day-session '/nightshift off' >/dev/null
expect "/nightshift off outside a running night marks nobody present" "$(marked)" ""

expect "/nightshift off prints nothing" "$(prompt "$repo" night-session ' \n/nightshift off')" ""
expect "/nightshift off names the session and the log" \
	"$([ "$(marked)" = 'night-session LOG-2026-10-17.md' ] && echo exact)" "exact"
progress LOG-2026-10-17.md
expect "Stop passes after /nightshift off" "$(stop "$repo" night-session)" ""
expect "a question passes after /nightshift off" \
	"$(tool "$repo" PreToolUse night-session AskUserQuestion)" ""
expect "a permission prompt passes after /nightshift off" \
	"$(tool "$repo" PermissionRequest night-session Bash)" ""
run "$repo" Notification night-session >/dev/null
expect "notification still logs after /nightshift off" \
	"$(tail -1 "$repo/.nightshift/LOG-2026-10-17.md")" "Permission prompt shown"
expect "a plain prompt keeps the pause" "$(prompt "$repo" night-session 'good morning')$(marked)" \
	"night-session LOG-2026-10-17.md"
expect "/nightshift prints nothing" "$(prompt "$repo" night-session '  /nightshift')" ""
expect "/nightshift ends the pause" "$(marked)" ""
progress LOG-2026-10-17.md
expect "Stop is blocked again after /nightshift" "$(stop "$repo" night-session)" "$block"
prompt "$repo" night-session '/nightshift off now' >/dev/null
expect "/nightshift off followed by text pauses" "$(marked)" "night-session LOG-2026-10-17.md"
prompt "$repo" night-session '/nightshift adversarial=thorough' >/dev/null
expect "/nightshift with arguments ends the pause" "$(marked)" ""
progress LOG-2026-10-17.md
expect "Stop is blocked again after /nightshift with arguments" \
	"$(stop "$repo" night-session)" "$block"
for text in '/nightshift-foo' '/nightshiftoff'; do
	prompt "$repo" night-session '/nightshift off' >/dev/null
	prompt "$repo" night-session "$text" >/dev/null
	expect "$text keeps the pause" "$(marked)" "night-session LOG-2026-10-17.md"
	progress LOG-2026-10-17.md
	expect "Stop passes after $text" "$(stop "$repo" night-session)" ""
done
prompt "$repo" night-session '/nightshift' >/dev/null
expect "/nightshift ends the pause after a longer command" "$(marked)" ""

printf 'day-session LOG-2026-10-17.md\n' >"$present"
expect "a marker naming another session does not silence this session" \
	"$(tool "$repo" PreToolUse night-session AskUserQuestion)" "$decision"
prompt "$repo" night-session '/nightshift' >/dev/null
expect "/nightshift keeps another session's marker" "$(marked)" "day-session"
printf 'night-session LOG-2026-10-16.md\n' >"$present"
expect "a marker naming another log does not silence this session" \
	"$(tool "$repo" PreToolUse night-session AskUserQuestion)" "$decision"
rm -f "$present"

git -C "$repo" worktree add -q "$repo.p" 2>/dev/null
mkdir -p "$repo.p/.nightshift"
printf 'night-session LOG-2026-10-17.md\n' >"$repo.p/.nightshift/.present"
prompt "$repo" night-session '/nightshift' >/dev/null
expect "/nightshift ends the pause in every worktree" \
	"$([ -e "$repo.p/.nightshift/.present" ] && echo present)" ""
git -C "$repo" worktree remove --force "$repo.p"

prompt "$repo" night-session '/nightshift off' >/dev/null
write_log LOG-2026-10-17.md "complete" night-session
prompt "$repo" night-session '/nightshift' >/dev/null
expect "/nightshift ends the pause while no night runs" "$(marked)" ""
write_log LOG-2026-10-18.md "in progress" night-session
expect "Stop is blocked in a new night after a paused one" "$(stop "$repo" night-session)" "$block"
printf 'night-session LOG-2026-10-17.md\n' >"$present"
progress LOG-2026-10-18.md
expect "a marker from the last night does not silence a new night" \
	"$(stop "$repo" night-session)" "$block"
rm -f "$present" "$repo/.nightshift/LOG-2026-10-18.md"
write_log LOG-2026-10-17.md "in progress" night-session

outside=$(mktemp -d)
printf -- '- 03:00 task 3 started\n' >>"$repo/.nightshift/LOG-2026-10-17.md"
expect "Stop is blocked outside a repository via the project dir" \
	"$(CLAUDE_PROJECT_DIR=$repo stop "$outside" night-session)" '"decision":"block"'
rm -rf "$outside"

nolog=$(mktemp -d)
git -C "$nolog" init -q
expect "passes a repository without a log" "$(run "$nolog" PermissionRequest night-session)" ""
rm -rf "$nolog"
expect "passes outside a repository" "$(run /tmp PermissionRequest night-session)" ""

if [ "$failures" -eq 0 ]; then
	echo "all passed"
else
	echo "$failures failed"
	exit 1
fi
