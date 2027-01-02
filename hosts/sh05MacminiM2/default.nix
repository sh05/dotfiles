{ lib, ... }:
{
  # Public personal host opts back into tools whose shared defaults are off.
  dotfiles.ai.claudeCode.enable = true;
  dotfiles.ai.antigravity.enable = true;
  dotfiles.goose.providerHelpers = [ "claude-acp" "chatgpt_codex" ];
  dotfiles.goose.claudeCodeForeground = true;

  # kube-calc / `kubectl calc`, pinned in lib/mkdarwin.nix.
  home-manager.users.sh05 =
    { kube-calc-pkg, ... }:
    {
      home.packages = [ kube-calc-pkg ];
    };

  # Terminal: Rex instead of the shared default Ghostty + Herdr. Rex rollout is
  # limited to this host on purpose (see "Rollout policy" in CLAUDE.md).
  # Install Rex.app first and run `make switch` from inside Rex.
  dotfiles.terminal = "rex";

  # Never let Homebrew cleanup uninstall undeclared casks (or zap their data)
  # on this host. Switching to Rex undeclares the ghostty cask; with "none"
  # Ghostty.app simply stays installed until removed by hand
  # (`brew uninstall --cask ghostty`). Note this also stops cleanup of any
  # other cask removed from the declarations — review `brew list --cask`
  # against them now and then.
  homebrew.onActivation.cleanup = lib.mkForce "none";

  # Host-specific configuration for sh05MacminiM2
  networking = {
    hostName = "sh05MacminiM2";
    computerName = "sh05MacminiM2";
  };

  # Personal Mac App Store apps (exclude these on work hosts)
  homebrew.masApps = {
    "Kindle" = 302584613;
    "LINE" = 539883307;
    "Xcode" = 497799835;
  };

  # Personal-only casks (exclude these on work hosts)
  homebrew.casks = [
    "google-chrome"
    "slack"
    "multipass"
  ];

  # 電源設定（常時稼働のMac mini向け。MacBookには適用しない）
  power = {
    sleep = {
      computer = "never"; # 自動スリープしない
      display = 10; # ディスプレイは10分でオフ
      harddisk = 10; # ディスクは10分でスリープ
    };
    restartAfterPowerFailure = true; # 停電後に自動再起動
  };

  # Enable SSH (optional, can be disabled if not needed)
  # services.openssh.enable = true;
}
