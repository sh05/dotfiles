-- Rex configuration (https://www.superlogical.com/rex/docs/customize/config).
--
-- Linked to ~/.config/rex/init.lua by home-manager (out-of-store, so edits
-- here are live after `rex config reload`). Rex keeps its state in
-- ~/Library/Application Support/rex, never next to this file.
--
-- What lives here: key bindings, custom actions, resume rules.
-- What does NOT: font, theme, Option-as-Alt, notifications. Those are app
-- settings (Settings… / Cmd+,) and can't be set from init.lua at load time.
-- See the "Rex" section of README.md for the one-time setup checklist.
--
-- Check:  rex config check   (exit 1 on errors)
-- Apply:  rex config reload  (no file watching)
-- Debug:  rex keymap         (shows every binding with its init.lua:N source)

local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

---------------------------------------------------------------------------
-- Prefix: Ctrl-k (carried over from herdr / tmux)
--
-- Rex has no prefix setting; each binding is a key sequence "ctrl+k>KEY".
-- Once ctrl+k starts a sequence it no longer reaches the shell, so
-- Ctrl-k Ctrl-k sends a literal Ctrl-k (zsh kill-line, nvim, ...).
-- Escape cancels a half-typed sequence. Rex's own Cmd-based defaults
-- (Cmd+D split, Cmd+T tab, Alt+Cmd+arrows focus, ...) keep working too.
---------------------------------------------------------------------------
local P = "ctrl+k>"

rex.bind(P .. "ctrl+k", "pane.send_key", { key = "ctrl+k" })

-- Ghostty-era Cmd+K = clear screen (it sent Ctrl-L). Replaces Rex's default
-- Cmd+K (session.switch); switching sessions stays on prefix+s / prefix+w.
rex.bind("cmd+k", "pane.send_key", { key = "ctrl+l" })

-- Splits: `|` side by side, `-` stacked (tmux-era keys).
-- Keys are written unshifted: `|` is shift+\ on a US layout. On a JIS
-- layout `|` is shift+¥ — check with `rex keymap` / press-test and adjust.
rex.bind(P .. "shift+\\", "pane.split", { direction = "right" })
rex.bind(P .. "-", "pane.split", { direction = "down" })

-- Pane focus (vim) / move (swap) / zoom / close
rex.bind(P .. "h", "pane.focus.left")
rex.bind(P .. "j", "pane.focus.down")
rex.bind(P .. "k", "pane.focus.up")
rex.bind(P .. "l", "pane.focus.right")
rex.bind(P .. "shift+h", "pane.move.left")
rex.bind(P .. "shift+j", "pane.move.down")
rex.bind(P .. "shift+k", "pane.move.up")
rex.bind(P .. "shift+l", "pane.move.right")
rex.bind(P .. "z", "pane.zoom")
rex.bind(P .. "x", "pane.close")
rex.bind(P .. "=", "pane.balance")
rex.bind(P .. "shift+p", "pane.rename")
rex.bind(P .. "tab", "pane.focus_next")
rex.bind(P .. "shift+tab", "pane.focus_previous")

-- Tabs. ctrl+] kept from tmux; its ctrl+[ twin is Escape, which would
-- cancel the sequence, so only prefix+p is bound for "previous".
rex.bind(P .. "c", "client.tab.new")
rex.bind(P .. "n", "client.tab.next")
rex.bind(P .. "p", "client.tab.previous")
rex.bind(P .. "ctrl+]", "client.tab.next")
rex.bind(P .. ",", "client.tab.rename")
rex.bind(P .. "shift+t", "client.tab.rename") -- herdr default
rex.bind(P .. "shift+x", "client.tab.close") -- herdr default
for i = 1, 9 do
  rex.bind(P .. tostring(i), "client.tab.goto", { index = i })
end

-- Sessions (herdr "workspaces"): w = herdr's picker key, s kept as well.
rex.bind(P .. "w", "session.switch")
rex.bind(P .. "s", "session.switch")
rex.bind(P .. "shift+n", "session.new")
rex.bind(P .. "shift+w", "session.rename")
rex.bind(P .. "shift+d", "session.close")
rex.bind(P .. "g", "pane.go_to")

-- UI (herdr defaults): ? key hints, b sidebar, o activity (jump to the
-- program that reported), R reload this file.
rex.bind(P .. "shift+/", "client.key_hints.show")
rex.bind(P .. "b", "client.sidebar.toggle")
rex.bind(P .. "o", "client.sidebar.activity.toggle")
rex.bind(P .. "shift+r", "client.config.reload")

-- Copy mode: prefix+v (tmux-era) or prefix+[ . Inside it Rex is vi-style
-- by default: v / V / Ctrl-v select, y / Enter yank, h j k l w b e, / ? n N.
rex.bind(P .. "v", "pane.copy_mode.enter")
rex.bind(P .. "[", "pane.copy_mode.enter")

-- Resize mode, like herdr's: prefix+r, then h/j/k/l or arrows repeatedly;
-- Escape, Enter or r leaves. Exclusive, so other keys are swallowed instead
-- of reaching the terminal.
rex.mode("resize", { exclusive = true })
rex.bind(P .. "r", "client.mode.enter", { name = "resize" })
for key, dir in pairs({
  h = "left", j = "down", k = "up", l = "right",
  left = "left", down = "down", up = "up", right = "right",
}) do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir })
end
rex.bind("resize/enter", "client.mode.exit")
rex.bind("resize/r", "client.mode.exit")

-- Command palette (search every action, including the custom ones below)
rex.bind(P .. "shift+;", "client.palette.toggle")

---------------------------------------------------------------------------
-- Custom actions (also in the command palette, and `rex do <name>`)
---------------------------------------------------------------------------

-- Working directory of the block an action was run from, or nil.
-- The terminal reports it as a file:// URL (OSC 7), not a plain path.
local function block_cwd(block_id)
  local ok, r = pcall(rex.block.call, TERMINAL, "pwd", { block_id = block_id })
  if not ok or type(r) ~= "table" then
    return nil
  end
  local url = r.pwd or r.url or r.path
  if type(url) ~= "string" or url == "" then
    return nil
  end
  local path = url:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(h)
    return string.char(tonumber(h, 16))
  end)
  if path == "" then
    return nil
  end
  return path
end

-- prefix+a: new tab in the current directory running `goose session`.
-- The command is typed into a shell via initial_input (not run as the tab's
-- program), so quitting goose leaves you at a prompt in the same directory.
-- The block is labelled "goose", so `ask-pane goose …` / `rex send -b goose`
-- can target it (with several goose tabs, use the ID instead).
rex.action({
  name = "goose_tab",
  title = "New Tab with Goose",
  category = "Agents",
  keywords = "goose agent ai",
  run = function(ctx, _)
    local options = { initial_input = "goose session\r" }
    local cwd = ctx.block_id and block_cwd(ctx.block_id)
    if cwd then
      options.cwd = cwd
    end
    local w, err = rex.session.new_window({
      window_label = "goose",
      layout = rex.layout.block({ flavor = SHELL, options = options }),
    })
    if err ~= nil then
      error(err, 0)
    end
    -- rex.layout.block only takes flavor/options, so label the block after.
    rex.session.set_block_label({ block_id = w.block_ids[1], label = "goose" })
  end,
})
rex.bind(P .. "a", "goose_tab")

-- prefix+i: battery / VPN / clock / kube context in a short pane below
-- (status-glance is a Nix-provided script; the pane closes on any key).
rex.action({
  name = "status_glance",
  title = "Show Status Glance",
  category = "Status",
  keywords = "battery vpn kube clock",
  run = function(_, _)
    local _, err = rex.session.new_split({
      -- Focus the new pane: status-glance closes on a key press, and without
      -- focus a zoomed pane would hide the split entirely.
      focus = true,
      direction = "vertical",
      side = "after",
      ratio = 0.7,
      layout = rex.layout.block({
        flavor = SHELL,
        options = { command = { "status-glance" } },
      }),
    })
    if err ~= nil then
      error(err, 0)
    end
  end,
})
rex.bind(P .. "i", "status_glance")

---------------------------------------------------------------------------
-- Session restore
--
-- Built-in rules resume Claude Code (via the hook `rex skill setup`
-- installs) and Codex/OpenCode/etc. once they report. Goose has no
-- built-in rule and does not report for resume (it does report its status,
-- OSC 7501, by itself), so a goose tab comes back as a shell in the same
-- directory.
---------------------------------------------------------------------------
