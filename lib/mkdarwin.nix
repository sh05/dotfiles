{ inputs }:

# Build a darwinSystem for a (machine, user) pair.
#   name : the darwinConfiguration / host name (used for `hosts/<name>`)
#   user : the macOS account name. Defaults to `name`; pass it explicitly
#          whenever the account name differs from the host name. There is no
#          hardcoded fallback, so a missing/wrong user surfaces immediately
#          instead of silently configuring the wrong account.
name:
{
  system ? "aarch64-darwin",
  user ? name,
  dotfilesRoot ? "/Users/${user}/ghq/github.com/sh05/dotfiles",
  hostModule ? ../hosts/${name},
}:

let
  inherit (inputs) nixpkgs nix-darwin home-manager;
  pkgs = nixpkgs.legacyPackages.${system};

  # gh extensions that are not in nixpkgs, packaged from flake inputs.
  # gh-branch is a single shell script (the input is `flake = false`).
  gh-branch-pkg = pkgs.stdenvNoCC.mkDerivation {
    pname = "gh-branch";
    version = "unstable";
    src = inputs.gh-branch;
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      install -Dm755 gh-branch $out/bin/gh-branch
    '';
  };

  # gh-ghq-cd ships its own flake exposing a `gh-ghq-cd` package.
  gh-ghq-cd-pkg = inputs.gh-ghq-cd.packages.${system}.gh-ghq-cd;

  # ccstatusline — Claude Code status line formatter, fetched from npm registry.
  # The npm tarball ships a pre-built Bun bundle at dist/ccstatusline.js.
  # To update: bump version, re-run nix-prefetch-url, update hash.
  ccstatusline-pkg = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "ccstatusline";
    version = "2.2.34";
    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/ccstatusline/-/ccstatusline-${version}.tgz";
      hash = "sha256-QFLRn4cDd34K01TxejG6dGa4j8ub8smSllqn401f34E=";
    };
    nativeBuildInputs = [ pkgs.makeWrapper ];
    dontConfigure = true;
    dontBuild = true;
    unpackPhase = ''
      tar xzf $src
      cd package
    '';
    installPhase = ''
      mkdir -p $out/lib/ccstatusline $out/bin
      cp -r . $out/lib/ccstatusline/
      makeWrapper ${pkgs.nodejs}/bin/node $out/bin/ccstatusline \
        --add-flags "$out/lib/ccstatusline/dist/ccstatusline.js"
    '';
  };

  # goose — AI agent CLI (github.com/block/goose). Upstream ships a prebuilt
  # aarch64-darwin binary, so we just unpack it.
  #
  # Why not pkgs.goose-cli: our locked nixpkgs has 1.55.0 (upstream 1.61.0) —
  # goose releases weekly, so nixpkgs always lags while the GUI cask tracks latest.
  # The gap matters: CLI and GUI share ~/.config/goose/config.yaml, and the
  # newer one migrates it in place on read, which the older one cannot parse.
  #
  # Why not the upstream flake: it sets doCheck = true with no skip list
  # (nixpkgs needs ~90 --skip flags for its dbus/keychain/network tests), drags
  # in rust-overlay plus a second nixpkgs that cannot `follows` ours, and has
  # no binary cache — CI builds every darwin config, so that would mean a full
  # v8 + tree-sitter + candle build on every push.
  #
  # The tarball holds exactly one file: ./goose (a ~273MB self-contained
  # binary), already signed by upstream — do not strip or re-sign it.
  #
  # NOTE: pin the versioned tag, never `stable`. `stable` is a rolling tag
  # whose assets are overwritten in place on each release, so a pinned hash
  # against it breaks without warning.
  #
  # To update (keep in sync with the block-goose cask — see `make goose-check`):
  #   v=1.61.0
  #   nix store prefetch-file --json \
  #     "https://github.com/block/goose/releases/download/v$v/goose-aarch64-apple-darwin.tar.gz" \
  #     | jq -r .hash
  goose-pkg = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "goose";
    version = "1.61.0";
    src = pkgs.fetchurl {
      url = "https://github.com/block/goose/releases/download/v${version}/goose-aarch64-apple-darwin.tar.gz";
      hash = "sha256-2YzExi2tpciHgwVSvzmtwo2HmU2xqN1/nKe9YEQfOno=";
    };
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    # The archive unpacks to ./goose with no wrapping directory, so the
    # default "cd into the single source dir" heuristic has nothing to find.
    unpackPhase = ''
      tar xzf $src
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 goose $out/bin/goose
      runHook postInstall
    '';
    meta = {
      description = "Open-source, extensible AI agent (prebuilt upstream release)";
      homepage = "https://github.com/block/goose";
      license = pkgs.lib.licenses.asl20;
      mainProgram = "goose";
      platforms = [ "aarch64-darwin" ];
    };
  };

  # herdr — terminal multiplexer for AI agents (github.com/herdrdev/herdr).
  # Upstream publishes a single prebuilt binary per platform (no archive).
  #
  # Why not pkgs.herdr: our locked nixpkgs has 0.9.0, but the sh05.goose
  # plugin (config/herdr/plugins/sh05.goose) reports a resume command after
  # `report-agent ... --`, which needs herdr >= 0.9.2. Drop this derivation
  # and go back to pkgs.herdr once nixpkgs catches up.
  #
  # NOTE: pin the versioned tag, never `latest`.
  #
  # To update:
  #   v=0.9.5
  #   nix store prefetch-file --json \
  #     "https://github.com/herdrdev/herdr/releases/download/v$v/herdr-macos-aarch64" \
  #     | jq -r .hash
  herdr-pkg = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "herdr";
    version = "0.9.5";
    src = pkgs.fetchurl {
      url = "https://github.com/herdrdev/herdr/releases/download/v${version}/herdr-macos-aarch64";
      hash = "sha256-+3fCIyoFqANUITgsiUOS9BdOTjihjkivPdApAVfDp+I=";
    };
    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/herdr
      runHook postInstall
    '';
    meta = {
      description = "Terminal workspace manager for AI coding agents (prebuilt upstream release)";
      homepage = "https://herdr.dev";
      mainProgram = "herdr";
      platforms = [ "aarch64-darwin" ];
    };
  };

  # clusterctl — Cluster API CLI (github.com/kubernetes-sigs/cluster-api).
  # Upstream publishes a single prebuilt binary per platform (no archive).
  #
  # Why not pkgs.clusterctl: our locked nixpkgs tracks the newest CAPI minor
  # (1.13.x), but the home lab runs CAPMOX (Proxmox provider) v0.9, which only
  # supports CAPI v1.11 / v1.12. So this is held on the v1.12 series on
  # purpose. Bump the minor only once CAPMOX supports a newer CAPI; within
  # v1.12, patch releases are safe to take. Do not also add pkgs.clusterctl.
  #
  # NOTE: pin the versioned tag, never `latest`. The Go binary carries the
  # linker's ad-hoc signature — do not strip it.
  #
  # To update:
  #   v=1.12.11
  #   nix store prefetch-file --json \
  #     "https://github.com/kubernetes-sigs/cluster-api/releases/download/v$v/clusterctl-darwin-arm64" \
  #     | jq -r .hash
  clusterctl-pkg = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "clusterctl";
    version = "1.12.11";
    src = pkgs.fetchurl {
      url = "https://github.com/kubernetes-sigs/cluster-api/releases/download/v${version}/clusterctl-darwin-arm64";
      hash = "sha256-dLQE/fa9d41b0D7IgRGaeWb6qF0b4iXiwSDsTHmtKjo=";
    };
    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/clusterctl
      runHook postInstall
    '';
    meta = {
      description = "Cluster API CLI, held on v1.12 for CAPMOX v0.9 (prebuilt upstream release)";
      homepage = "https://cluster-api.sigs.k8s.io";
      license = pkgs.lib.licenses.asl20;
      mainProgram = "clusterctl";
      platforms = [ "aarch64-darwin" ];
    };
  };

  # kube-calc — Kubernetes CPU/memory requests calculator (github.com/sh05/kube-calc).
  # Not in nixpkgs. The release archive holds two binaries: `kube-calc` and
  # `kubectl-calc`, which kubectl picks up from PATH as `kubectl calc` (no krew).
  # Installed per host (hosts/<name>/default.nix), not from nix/home.
  #
  # NOTE: pin the versioned tag, never `latest`.
  #
  # To update:
  #   v=0.1.0
  #   nix store prefetch-file --json \
  #     "https://github.com/sh05/kube-calc/releases/download/v$v/kube-calc_${v}_darwin_arm64.tar.gz" \
  #     | jq -r .hash
  kube-calc-pkg = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "kube-calc";
    version = "0.1.0";
    src = pkgs.fetchurl {
      url = "https://github.com/sh05/kube-calc/releases/download/v${version}/kube-calc_${version}_darwin_arm64.tar.gz";
      hash = "sha256-ZAg4kO0JAK77ZDMFGKhGRcvVXkmXlGyyfed3r2sGge8=";
    };
    # The archive has no wrapping directory.
    sourceRoot = ".";
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 -t $out/bin kube-calc kubectl-calc
      runHook postInstall
    '';
    meta = {
      description = "Calculate Kubernetes workload CPU/memory requests and limits (prebuilt upstream release)";
      homepage = "https://github.com/sh05/kube-calc";
      license = pkgs.lib.licenses.asl20;
      mainProgram = "kube-calc";
      platforms = [ "aarch64-darwin" ];
    };
  };

  # claude-agent-acp — ACP adapter behind goose's `claude-acp` provider.
  # Installed only where dotfiles.goose.providerHelpers lists "claude-acp".
  #
  # Why not pkgs.claude-agent-acp: our locked nixpkgs has 0.107.0 wrapped around
  # its own claude-code, and the model list comes from that binary: `opus` is
  # Opus 5.5 there and 5.6 here. The release zip holds the adapter and the
  # matching `claude`, which the adapter looks up next to itself. Keep that
  # `claude` out of bin/ (it would collide with pkgs.claude-code), and do not
  # strip or re-sign either binary.
  #
  # To update:
  #   v=0.119.2
  #   nix store prefetch-file --json \
  #     "https://github.com/agentclientprotocol/claude-agent-acp/releases/download/v$v/claude-agent-acp-darwin-arm64.zip" \
  #     | jq -r .hash
  #
  # Takes the system's pkgs: the bundled claude is unfree, and allowUnfree
  # (nix/modules/shared.nix) does not apply to the plain `pkgs` above.
  mkClaudeAgentAcp = pkgs: pkgs.stdenvNoCC.mkDerivation rec {
    pname = "claude-agent-acp";
    version = "0.119.2";
    src = pkgs.fetchurl {
      url = "https://github.com/agentclientprotocol/claude-agent-acp/releases/download/v${version}/claude-agent-acp-darwin-arm64.zip";
      hash = "sha256-ChdWbeBm5mhF8yhRasmqC7mDHJq8MjLv34diNZ1O8pQ=";
    };
    nativeBuildInputs = [ pkgs.unzip ];
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;
    unpackPhase = ''
      unzip -q $src
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 -t $out/libexec/claude-agent-acp claude-agent-acp claude
      mkdir -p $out/bin
      ln -s $out/libexec/claude-agent-acp/claude-agent-acp $out/bin/claude-agent-acp
      runHook postInstall
    '';
    meta = {
      description = "ACP adapter for Claude Code (prebuilt upstream release)";
      homepage = "https://github.com/agentclientprotocol/claude-agent-acp";
      # The adapter is Apache-2.0; the bundled claude binary is proprietary.
      license = with pkgs.lib.licenses; [ asl20 unfree ];
      mainProgram = "claude-agent-acp";
      platforms = [ "aarch64-darwin" ];
    };
  };

  specialArgs = {
    inherit inputs;
    configName = name;
    currentUser = user;
    username = user; # backward compatibility
    inherit dotfilesRoot;
  };
in
nix-darwin.lib.darwinSystem {
  inherit system specialArgs;

  modules = [
    hostModule
    ../nix/modules/ai-tools.nix
    ../nix/darwin
    ../nix/modules/shared.nix
    home-manager.darwinModules.home-manager
    (
      { config, pkgs, ... }:
      {
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          backupFileExtension = "backup";
          extraSpecialArgs = specialArgs // {
            inherit
              gh-branch-pkg
              gh-ghq-cd-pkg
              ccstatusline-pkg
              goose-pkg
              herdr-pkg
              clusterctl-pkg
              kube-calc-pkg
              ;
            claude-agent-acp-pkg = mkClaudeAgentAcp pkgs;

            # Bridge only the public typed AI/Goose policy into Home Manager.
            # Keep the public mkDarwin call contract and unrelated Darwin
            # configuration out of HM's special arguments.
            dotfilesPolicy = {
              inherit (config.dotfiles) terminal;
              ai = {
                claudeCode = {
                  inherit (config.dotfiles.ai.claudeCode) enable;
                };
                antigravity = {
                  inherit (config.dotfiles.ai.antigravity) enable;
                };
              };
              goose = {
                inherit (config.dotfiles.goose)
                  claudeCodeForeground
                  configMode
                  providerHelpers
                  seedSource
                  ;
              };
            };
          };
          users.${user} = {
            imports = [
              ../nix/home
              inputs.akari-theme.homeModules.akari
            ];
          };
        };
      }
    )
  ];
}
