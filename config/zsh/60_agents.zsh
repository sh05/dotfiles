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
  # Rex (dotfiles.terminal = "rex"). <pane> is a block ID, label, position,
  # or ID suffix of 4+ characters (`rex ls` lists them). Waits while the
  # target reports `working` via OSC 7501 (Goose through the sh05-goose
  # plugin; other agents only if they report it). A target that never
  # reports is read after 15s.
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
