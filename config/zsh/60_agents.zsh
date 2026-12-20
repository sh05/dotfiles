# Provider-neutral Rex pane orchestration.
# Goose provider-specific wrappers live in config/zsh/61_goose_provider_helpers.zsh.
# That generated file is present only when selected by the typed host policy.
#
# ask-pane <block-id-or-label> <prompt...>
#   Types <prompt> into another Rex terminal (an agent's pane), waits while
#   that terminal reports `working` via OSC 7501 (Claude Code through Rex's
#   hook, Goose through the sh05-goose plugin), then prints its screen.
#   Targets resolve like every rex command: full ID, label, position, or an
#   ID suffix of 4+ characters (`rex ls` lists them).
#   ASK_PANE_TIMEOUT_MS (default 600000) bounds the wait.
if [[ -n "${REX_BLOCK:-}" ]] && has 'rex'; then
  ask-pane() {
    if (( $# < 2 )); then
      print -u2 "usage: ask-pane <block-id-or-label> <prompt...>"
      return 2
    fi
    local target="$1"
    shift
    # --submit pastes and presses Enter as one input, so nothing interleaves.
    print -rn -- "$*" | rex send --submit -b "$target" || return

    # Shape-agnostic: any status record in state "working" counts as busy.
    _ask_pane_busy() {
      rex block call -b "$1" program_status 2>/dev/null \
        | jq -e '[.. | objects | select(.state? == "working")] | length > 0' >/dev/null 2>&1
    }

    local timeout_s=$(( ${ASK_PANE_TIMEOUT_MS:-600000} / 1000 ))
    local start=$SECONDS seen_working=0
    while (( SECONDS - start < timeout_s )); do
      if _ask_pane_busy "$target"; then
        seen_working=1
      elif (( seen_working )) || (( SECONDS - start >= 15 )); then
        # Finished, or the agent never reported (no hook): read what's there.
        break
      fi
      sleep 1
    done
    unfunction _ask_pane_busy
    if (( SECONDS - start >= timeout_s )); then
      print -u2 "ask-pane: timed out after ${timeout_s}s; printing the screen anyway"
    fi
    rex capture -b "$target" --trim --unwrap
  }
fi
