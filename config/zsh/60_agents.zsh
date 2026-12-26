# Provider-neutral agent pane orchestration (Rex or Herdr, whichever this
# shell runs in). Goose provider-specific wrappers live in
# config/zsh/61_goose_provider_helpers.zsh. That generated file is present
# only when selected by the typed host policy.
#
# ask-pane <pane> <prompt...>
#   Types <prompt> into another agent's pane, waits for that agent to finish
#   its turn, then prints what it shows.
#   ASK_PANE_TIMEOUT_MS (default 600000) bounds the wait.
if [[ -n "${REX_BLOCK:-}" ]] && has 'rex'; then
  # Rex (dotfiles.terminal = "rex"). <pane> is a block ID, label (goose tabs
  # opened with prefix+a are labelled "goose"), position, or ID suffix of 4+
  # characters (`rex ls` lists them). Waits on the status the target reports
  # via OSC 7501 (goose >= 1.61 reports it itself); a target that never
  # reports is read after 15s.
  #   exit 0: turn finished   1: timed out or not sent   3: agent is waiting on you
  #   (approval / question)   4: the turn ended in an error (provider, model,
  #   usage limit, ...). The screen is printed unless sending failed.
  #   ASK_PANE_LINES (default 200) limits how much of the screen is printed.
  ask-pane() {
    if (( $# < 2 )); then
      print -u2 "usage: ask-pane <block-id-or-label> <prompt...>"
      return 2
    fi
    local target="$1"
    shift
    # `rex send` types text verbatim: no paste framing, no Enter. Frame it as a
    # bracketed paste when the target supports that, so newlines in the prompt
    # don't submit it early; otherwise fold them into spaces.
    # Failures return 1: rex's own "not found" status is 3, which here means
    # "waiting on you".
    local prompt="$*" modes
    modes=$(rex block call -b "$target" modes) || return 1
    if jq -e 'any(.modes[]?; .number == 2004 and .set)' <<< "$modes" > /dev/null; then
      prompt=$'\e[200~'"$prompt"$'\e[201~'
    else
      prompt="${prompt//$'\n'/ }"
    fi
    print -rn -- "$prompt" | rex send -b "$target" || return 1
    # Let a TUI finish handling the paste, or it may swallow the Enter.
    sleep 0.3
    rex send-key -b "$target" enter || return 1

    # Prints "blocked", "working", "error" or nothing. Shape-agnostic: looks at every
    # record's `state`, wherever it sits in the reply.
    _ask_pane_state() {
      rex block call -b "$1" program_status 2>/dev/null | jq -r '
        [.. | objects | .state? | strings] as $s
        | if any($s[]; . == "blocked") then "blocked"
          elif any($s[]; . == "working") then "working"
          elif any($s[]; . == "error") then "error"
          else empty end' 2>/dev/null
    }

    local timeout_s=$(( ${ASK_PANE_TIMEOUT_MS:-600000} / 1000 ))
    local start=$SECONDS seen_working=0 state rc=1
    while (( SECONDS - start < timeout_s )); do
      state=$(_ask_pane_state "$target")
      if [[ $state == blocked ]]; then
        print -u2 "ask-pane: $target is waiting for your approval or answer"
        rc=3
        break
      elif [[ $state == working ]]; then
        seen_working=1
      elif (( seen_working )) || (( SECONDS - start >= 15 )); then
        # Finished, or the agent never reported: read what's there.
        rc=0
        if [[ $state == error ]]; then
          print -u2 "ask-pane: $target reported an error"
          rc=4
        fi
        break
      fi
      sleep 1
    done
    unfunction _ask_pane_state
    if (( rc == 1 )); then
      print -u2 "ask-pane: timed out after ${timeout_s}s; printing the screen anyway"
    fi
    rex capture -b "$target" --trim --unwrap | tail -n "${ASK_PANE_LINES:-200}"
    return $rc
  }
elif has 'herdr'; then
  # Herdr (dotfiles.terminal = "ghostty-herdr", the default).
  # <pane> is a pane id or agent name.
  ask-pane() {
    if (( $# < 2 )); then
      print -u2 "usage: ask-pane <pane-id-or-agent-name> <prompt...>"
      return 2
    fi
    local target_pane="$1"
    shift
    herdr agent prompt "$target_pane" "$*" --wait \
      --timeout "${ASK_PANE_TIMEOUT_MS:-600000}" || return
    herdr agent read "$target_pane"
  }
fi

# goose-peek [session-id]
#   Read-only look at goose's session database, e.g. to see whether a subagent
#   that shows nothing in its parent's window is still working.
#   Without an ID: the 10 most recently updated sessions, subagents included.
#   With one: the age of its last record and its last 5 text messages.
#   Nothing is recorded while a long tool call runs, so an old record alone
#   does not prove that the session is stuck.
#   Reads goose's internal schema; a goose upgrade may break it.
if has 'goose' && has 'sqlite3'; then
  goose-peek() {
    local db="${XDG_DATA_HOME:-$HOME/.local/share}/goose/sessions/sessions.db"
    if (( $# > 1 )) || [[ -n "${1:-}" && ! "$1" =~ '^[0-9]+_[0-9]+$' ]]; then
      print -u2 "usage: goose-peek [session-id]"
      return 2
    fi
    if [[ ! -r "$db" ]]; then
      print -u2 "goose-peek: cannot read $db"
      return 1
    fi
    if [[ -z "${1:-}" ]]; then
      sqlite3 -readonly -box "$db" "
        select id, session_type as type, substr(name, 1, 30) as name,
               datetime(updated_at, 'localtime') as updated
        from sessions order by updated_at desc limit 10"
      return
    fi
    local last
    last=$(sqlite3 -readonly "$db" "
      select datetime(max(created_timestamp), 'unixepoch', 'localtime')
             || ' (' || (strftime('%s', 'now') - max(created_timestamp)) || 's ago)'
      from messages where session_id = '$1'") || return 1
    if [[ -z "$last" ]]; then
      print -u2 "goose-peek: no messages for session $1"
      return 1
    fi
    print -r -- "last record: $last"
    sqlite3 -readonly "$db" "
      select char(10) || datetime(m.created_timestamp, 'unixepoch', 'localtime')
             || '  ' || substr(json_extract(j.value, '\$.text'), 1, 300)
      from messages m, json_each(m.content_json) j
      where m.session_id = '$1' and m.role = 'assistant'
        and json_extract(j.value, '\$.type') = 'text'
      order by m.id desc limit 5"
  }
fi
