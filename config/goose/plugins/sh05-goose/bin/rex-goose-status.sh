#!/usr/bin/env bash
# goose hook -> Rex tab status bridge (Program Status Protocol, OSC 7501).
#
#   rex-goose-status.sh <idle|working|done|clear>
#
# Writes one OSC 7501 report to the controlling terminal, so Rex shows a
# spinner / "done" dot on the tab running goose. The protocol is generic, so
# this is harmless in any other terminal, but it only runs inside Rex
# (REX_BLOCK is set in every Rex terminal) to keep other terminals clean.
#
# Must never fail or block goose: stdin is always drained, every write is
# guarded, and the script always exits 0.
set -u

STATE="${1:-}"

# Always drain stdin so goose never blocks writing the hook payload.
cat >/dev/null 2>&1 || true

[ -n "${REX_BLOCK:-}" ] || exit 0
case "$STATE" in
  idle | working | done | clear) ;;
  *) exit 0 ;;
esac

# Each report replaces the record completely, so `app` goes in every one.
# `clear` with no id removes every record on the terminal.
if [ "$STATE" = clear ]; then
  report="state=clear"
else
  report="state=$STATE:app=goose"
fi

# Hooks have no stdout to the terminal; write straight to the controlling tty.
{ printf '\033]7501;%s\033\\' "$report" >/dev/tty; } 2>/dev/null || true
exit 0
