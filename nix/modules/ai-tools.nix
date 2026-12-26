{
  lib,
  config,
  pkgs,
  username,
  dotfilesRoot,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.dotfiles;
  home = config.home-manager.users.${username}.home.homeDirectory;
  gooseTarget = "${config.home-manager.users.${username}.xdg.configHome}/goose/config.yaml";
  herdrTarget = "${config.home-manager.users.${username}.xdg.configHome}/herdr/config.toml";
  ownershipPreflight = pkgs.writeShellScript "dotfiles-ai-ownership-preflight" (''
    set -e
    ${pkgs.python3}/bin/python3 ${../home/goose-config-activation.py} preflight \
      --home ${lib.escapeShellArg home} \
      --target ${lib.escapeShellArg gooseTarget} \
      --store-dir ${lib.escapeShellArg builtins.storeDir} \
      --legacy-source ${lib.escapeShellArg "${dotfilesRoot}/config/goose/config.yaml"}
  '' + lib.optionalString (cfg.terminal == "ghostty-herdr") ''
    ${pkgs.python3}/bin/python3 ${../home/goose-config-activation.py} preflight \
      --home ${lib.escapeShellArg home} \
      --target ${lib.escapeShellArg herdrTarget} \
      --store-dir ${lib.escapeShellArg builtins.storeDir} \
      --legacy-source ${lib.escapeShellArg "${dotfilesRoot}/config/herdr/config.toml"} \
      --label herdr
  '');
in
{
  options.dotfiles = {
    # Terminal stack. Shared default stays on the established Ghostty + Herdr
    # setup: hosts outside this repo (wrapper flakes calling lib.mkDarwin)
    # must not change behaviour on a `nix flake update dotfiles`. A host opts
    # into Rex explicitly in hosts/<name>/default.nix.
    terminal = mkOption {
      type = types.enum [ "ghostty-herdr" "rex" ];
      default = "ghostty-herdr";
      description = ''
        ghostty-herdr: Ghostty cask + Herdr multiplexer (auto-started from zsh)
        and the Herdr flavour of the sh05-goose plugin.
        rex: Rex.app (installed by hand, no cask) with config/rex/init.lua,
        no Ghostty or Herdr, and the OSC 7501 flavour of the Goose plugin.
        Switching to rex drops the ghostty cask, which cleanup = "zap" removes
        together with its data.
      '';
    };

    ai = {
      claudeCode.enable = mkOption {
        type = types.bool;
        default = false;
        description = "Whether this host installs Claude Code and its status-line integration.";
      };

      antigravity.enable = mkOption {
        type = types.bool;
        default = false;
        description = "Whether this host installs the Antigravity CLI and GUI cask.";
      };
    };

    goose = {
      configMode = mkOption {
        type = types.enum [ "unmanaged" "seed" ];
        default = "unmanaged";
        description = ''
          Ownership policy for ~/.config/goose/config.yaml. unmanaged leaves it
          alone; seed copies seedSource once, only when no directory entry exists.
        '';
      };

      providerHelpers = mkOption {
        type = types.listOf (types.enum [ "claude-acp" "claude-code" "chatgpt_codex" ]);
        default = [ ];
        description = ''
          Goose provider-specific shell helpers to generate. This is a Nix
          distribution policy, not a Goose configuration field. claude-acp and
          claude-code (deprecated by Goose) both define g-claude, so select at
          most one; claude-acp also installs the claude-agent-acp adapter.
        '';
      };

      claudeCodeForeground = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Define a zsh wrapper that starts goose with
          CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1, so Claude Code under the
          claude-acp and claude-code providers finishes its work inside the
          turn. Goose shows Claude Code's output only while a prompt is in
          flight; turns it starts by itself are delayed or lost.
        '';
      };

      seedSource = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          Reviewed, non-secret template copied by configMode = "seed" when the
          runtime config path has no directory entry. Nix may copy this path
          to the store; never use runtime state, credentials, or secrets.
        '';
      };
    };
  };

  # Home Manager runs in postActivation, after Homebrew and other system
  # changes. Check mutable Goose and Herdr configs before those effects, then
  # repeat before HM's write boundary. darwin-rebuild may already have set
  # the system profile before this activation script starts.
  config.system.build.aiOwnershipPreflight = ownershipPreflight;
  config.system.activationScripts.preActivation.text = lib.mkBefore ''
    echo "Checking Goose and Herdr config ownership before system activation" >&2
    /usr/bin/sudo -u ${lib.escapeShellArg username} --set-home ${ownershipPreflight}
  '';

  config.assertions = [
    {
      assertion = cfg.goose.configMode != "seed" || cfg.goose.seedSource != null;
      message = "dotfiles.goose.seedSource is required when dotfiles.goose.configMode = \"seed\".";
    }
    {
      assertion =
        !(builtins.any (name: builtins.elem name cfg.goose.providerHelpers) [ "claude-acp" "claude-code" ])
        || cfg.ai.claudeCode.enable;
      message = ''
        dotfiles.goose.providerHelpers includes "claude-acp" or "claude-code",
        but dotfiles.ai.claudeCode.enable is false. Enable Claude Code
        explicitly or remove the Claude Code Goose helper.
      '';
    }
    {
      assertion =
        !(builtins.all (name: builtins.elem name cfg.goose.providerHelpers) [ "claude-acp" "claude-code" ]);
      message = ''
        dotfiles.goose.providerHelpers includes both "claude-acp" and
        "claude-code", which define the same g-claude helper. Select one.
      '';
    }
  ];
}
