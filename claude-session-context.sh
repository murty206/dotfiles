#!/usr/bin/env bash
# SessionStart hook — says whether the context Claude is about to work in is
# fresh, and counts compactions so a session that has outgrown itself says so
# instead of quietly getting more expensive.
#
# Install: see README. Nothing here is host-specific; safe on a shared machine.
#
#   "hooks": {
#     "SessionStart": [
#       { "matcher": "startup|clear",
#         "hooks": [{ "type": "command",
#                     "command": "bash ~/.claude/session-context.sh startup-or-clear" }] },
#       { "matcher": "resume|fork",
#         "hooks": [{ "type": "command",
#                     "command": "bash ~/.claude/session-context.sh carried-over" }] },
#       { "matcher": "compact",
#         "hooks": [{ "type": "command",
#                     "command": "bash ~/.claude/session-context.sh compact" }] }
#     ]
#   }
#
# The "hooks" wrapper is load-bearing: a "SessionStart" key at the top level of
# settings.json parses fine and is ignored, and the only symptom is this script
# never running.
#
# The kind of start arrives as $1 rather than being read from stdin. The matcher
# values are documented; a "source" field in the SessionStart payload is not, and
# a hook that guesses at an undocumented field fails silently the day it changes.
#
# stdout from a SessionStart hook is inserted into the context Claude can read,
# which is the whole delivery mechanism here — /acilis reads the FRESH line and
# refuses to open a session on a context that is carrying yesterday's work.
#
# Never exits non-zero and never blocks: a hook that fails at session start is a
# session that starts wrong, and the cost of being wrong here is a false warning
# on every single launch.

set -u

KIND="${1:-unknown}"

# Where the counter lives. CLAUDE_PROJECT_DIR is exported for hook commands;
# PWD is the fallback for a launch that has no project.
STATE_DIR="${CLAUDE_PROJECT_DIR:-$PWD}/.claude"
COUNTER="$STATE_DIR/compact-count"

# How many compactions before the session is called too long. Three since
# 2026-10-27 (murty): two fired on a hardware-trial day whose one question held
# all day — the context was filled by log and CAN-dump reads, not by new
# questions. It was two from 2026-08-28: one is normal on a working afternoon,
# and the second was taken to mean the session had become a container.
#
# What it asks for is "split", not "close", and the difference is the whole
# point: a session that closes with its question still open writes a half-entry
# into the log, and a log of half-entries is worth less than no log. The
# compaction count is not a new rule, it is an existing one becoming visible —
# a question that will not close in one session was scoped too big.
# 2026-12-31 (murty): raised 3 -> 6. "oturum sıkıştırma uyarısını 6 yapalım" -- said at the close of a
# session that hit 3 on one topic he was finishing, not a session that had outgrown its question.
COMPACT_LIMIT=6

mkdir -p "$STATE_DIR" 2>/dev/null || true

case "$KIND" in
    startup-or-clear)
        # A fresh context is also a fresh compaction count.
        rm -f "$COUNTER" 2>/dev/null || true
        printf 'session-context: FRESH — this session began at startup or /clear\n'
        ;;

    carried-over)
        printf 'session-context: CARRIED OVER — resumed or forked; the previous context is still loaded, NOT a fresh start\n'
        ;;

    compact)
        n=0
        [ -f "$COUNTER" ] && n=$(cat "$COUNTER" 2>/dev/null)
        case "$n" in ''|*[!0-9]*) n=0 ;; esac
        n=$((n + 1))
        printf '%s\n' "$n" > "$COUNTER" 2>/dev/null || true

        printf 'session-context: COMPACTED — compaction %d of this session; NOT a fresh context\n' "$n"
        if [ "$n" -ge "$COMPACT_LIMIT" ]; then
            printf 'session-context: ACTION — %d compactions. Say this to the user unprompted, before continuing, once, plainly, and do not repeat it every turn: the session has outgrown its question, so SPLIT THE QUESTION rather than just closing. Name the part that is finished and the part that is not; close the finished part with /kapanis, put the rest on the queue as its own item, then /clear and /acilis. Closing without splitting writes a half-entry into the log, which is the failure this is meant to prevent, not a smaller version of it.\n' "$n"
        fi
        ;;

    *)
        printf 'session-context: UNKNOWN start kind (%s)\n' "$KIND"
        ;;
esac

exit 0
