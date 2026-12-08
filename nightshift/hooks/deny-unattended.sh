#!/usr/bin/env bash
# Nightshift's unattended hook. Install it in ~/.claude/settings.json for PreToolUse with
# matcher AskUserQuestion|EnterPlanMode|ExitPlanMode, for PermissionRequest (all tools), for
# Notification with matcher permission_prompt, for UserPromptSubmit, and for Stop. Any other
# event gets no output.
#
# It acts only in a session running a night: one whose id is recorded as `Session:` in a
# .nightshift/LOG-*.md whose Status is `in progress` or `waiting for Codex`, in any worktree
# of the repository. Subagents carry their parent's session id, so they are covered.
# Every other session gets no output, so its prompts appear as usual.
#
# UserPromptSubmit, no output: `/nightshift off` in a running night pauses it for the user:
# write `<session id> <log file name>` to .nightshift/.present beside the log. Any other
# prompt starting with the whole word /nightshift resumes (not /nightshift-foo): remove every .present this session wrote, in every
# .nightshift directory searched below, whether or not a night runs yet. Every other prompt,
# the watchdog's included, changes nothing. While .present names this session and the chosen
# log, every event below except Notification gets no output; a marker from an earlier night's
# log never silences a new one.
#
# AskUserQuestion and EnterPlanMode (PreToolUse or PermissionRequest): deny the call and have
# the session write a decision entry in the log instead, then act on it.
# ExitPlanMode: allow it, and have the session record the plan it approved as a decision.
# PermissionRequest for any other tool: deny the call, so it ends as a blocker instead of a
# stalled night. PreToolUse for any other tool: no output.
# Notification: a prompt was shown anyway; record it in the log's timeline.
# Stop, only while Status is `in progress`: block it, unless the log is unchanged since the
# last block (its checksum is kept in .nightshift/.stop-guard beside the log); then let the
# session stop, note it in the timeline, and leave the retry to the watchdog.
input=$(cat)
session=$(printf '%s' "$input" | grep -o '"session_id" *: *"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
event=$(printf '%s' "$input" | grep -o '"hook_event_name" *: *"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
tool=$(printf '%s' "$input" | grep -o '"tool_name" *: *"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
[ -n "$session" ] || exit 0

# The log lives at the root of the checkout that started the night, which can be any
# worktree of this repository, while the call may come from a task worktree. Search them all,
# this checkout's root, and the root of the folder the session started in
# (CLAUDE_PROJECT_DIR): with a separate git directory, the list names that directory instead.
top=$(git rev-parse --show-toplevel 2>/dev/null) ||
	top=$(git -C "${CLAUDE_PROJECT_DIR:-.}" rev-parse --show-toplevel 2>/dev/null) || exit 0
worktrees=$(git -C "$top" worktree list --porcelain)
dirs=("$top"/.nightshift)
if started=$(git -C "${CLAUDE_PROJECT_DIR:-.}" rev-parse --show-toplevel 2>/dev/null); then
	dirs+=("$started"/.nightshift)
fi
while IFS= read -r line; do
	[[ $line == "worktree "* ]] && dirs+=("${line#worktree }"/.nightshift)
done <<<"$worktrees"
log=""
for dir in "${dirs[@]}"; do
	for f in "$dir"/LOG-*.md; do
		[ -f "$f" ] || continue
		grep -qE '^Status: (in progress|waiting for Codex)$' "$f" || continue
		grep -qxF "Session: $session" "$f" || continue
		[ -n "$log" ] && [[ ${f##*/} < ${log##*/} ]] || log=$f # keep the newest by file name
	done
done

# Before the running-night check: the first /nightshift of a new night has no running log yet.
lead='"prompt" *: *"([[:space:]]|\\[nrt])*/nightshift'
if [ "$event" = UserPromptSubmit ]; then
	if printf '%s' "$input" | grep -qE "$lead"'([[:space:]]|\\[nrt])+off([[:space:]]|\\[nrt]|")'; then
		[ -n "$log" ] && printf '%s %s\n' "$session" "${log##*/}" >"${log%/*}/.present"
	elif printf '%s' "$input" | grep -qE "$lead"'([[:space:]]|\\[nrt]|")'; then
		for dir in "${dirs[@]}"; do
			owner=""
			[ -f "$dir/.present" ] && read -r owner _ <"$dir/.present"
			[ "$owner" = "$session" ] && rm -f "$dir/.present"
		done
	fi
	exit 0
fi
[ -n "$log" ] || exit 0

# The user paused this night with /nightshift off: step aside, but keep logging shown prompts.
present=${log%/*}/.present
if [ "$event" != Notification ] && [ -f "$present" ] &&
	[ "$(cat "$present")" = "$session ${log##*/}" ]; then
	exit 0
fi

decision='Unattended nightshift: nobody can answer. Do not ask and do not enter plan mode. Write a decision entry in the nightshift log: the issue, described with one or more examples; the options; the pros and cons of each, with examples where they help; your choice; why; and how to reverse it. Then act on it and continue. This is a decision, not a blocker.'
case $event:$tool in
Notification:*)
	printf -- '- %s Permission prompt shown although nightshift denies them: this session may be waiting for an approval.\n' \
		"$(date +%H:%M)" >>"$log"
	;;
Stop:*)
	grep -qx 'Status: in progress' "$log" || exit 0
	guard=${log%/*}/.stop-guard
	if [ -f "$guard" ] && [ "$(cat "$guard")" = "$(cksum <"$log")" ]; then
		# Stopped again with no progress in the log since the last block: let it stop.
		printf -- '- %s Stop hook: stopped twice without progress; the watchdog retries.\n' \
			"$(date +%H:%M)" >>"$log"
		cksum <"$log" >"$guard"
	else
		cksum <"$log" >"$guard"
		printf '%s\n' '{"decision":"block","reason":"Unattended nightshift is still in progress and nobody will answer a question. If you were about to ask one, write it as a decision entry in the log (issue with examples, options, pros and cons of each, choice, why, how to reverse), act on it, and continue the Work loop. If no task is left todo, finish the night as the nightshift skill describes."}'
	fi
	;;
PreToolUse:AskUserQuestion | PreToolUse:EnterPlanMode)
	printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$decision"
	;;
PreToolUse:ExitPlanMode)
	printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","additionalContext":"Unattended nightshift: record the plan you just approved yourself as a decision entry in the nightshift log, then carry it out."}}'
	;;
PreToolUse:*) ;;
PermissionRequest:AskUserQuestion | PermissionRequest:EnterPlanMode)
	printf '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"%s"}}}\n' "$decision"
	;;
PermissionRequest:ExitPlanMode)
	printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
	;;
PermissionRequest:*)
	printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Unattended: nobody can approve this call. Do not retry it or work around it. Log it under Needs you in the nightshift log as a blocker, with the exact tool call, then continue with the next step."}}}'
	;;
*) ;;
esac
