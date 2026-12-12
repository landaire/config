{
  flake.darwinModules.apps = {
    pkgs,
    lib,
    isPersonal,
    inputs,
    ...
  }: let
    inherit (lib.modules) mkIf mkMerge;
    pkgLists = import ./packages.nix {inherit pkgs inputs;};
  in {
    config = mkMerge [
      {
        # The CLI is bundled with radicle-node. Pin the exception so a version
        # change requires reviewing its unauthenticated private-repo transport.
        nixpkgs.config.permittedInsecurePackages = ["radicle-node-1.10.3"];

        # Unfree allowlist (replaces blanket allowUnfree). Extend as builds reveal more.
        allowedUnfreePackageNames = [
          "claude-code"
          "google-cloud-sdk"
          "dotnet-sdk"
          "antigravity-cli"
        ];

        # COMMON CLI (home-owned tools omitted: nushell/zoxide/starship/atuin/jj/lazyjj/difftastic/bat/ripgrep)
        environment.systemPackages = pkgLists.common ++ pkgLists.workstation;

        # COMMON HOMEBREW
        homebrew.brews = [
          "coreutils"
        ];
        homebrew.casks = [
          "zed"
          "raycast"
          "firefox"
          "helium-browser"
          "jordanbaird-ice"
          "monodraw"
          "keepingyouawake"
          "speedcrunch"
        ];
      }

      (mkIf isPersonal {
        environment.systemPackages = pkgLists.personal;

        homebrew.brews = [
          "twitch-cli"
        ];
        homebrew.casks = [
          "tailscale-app"
          "iina"
          "audacity"
          "chatterino"
          "DevUtils"
          "handbrake-app"
          "macfuse"
          "keycastr"
          "spotify"
          "cleanshot"
          "proton-mail"
          "proton-pass"
          "proton-drive"
          "protonvpn"
          "obsidian"
          "discord"
          "signal"
          "telegram"
          "claude"
          "transmit"
          "glide"
          "bitwarden"
        ];
        homebrew.masApps = {
          "WhatsApp" = 310633997;
          "Peek" = 1554235898;
          "Windows" = 1295203466;
          "Xcode" = 497799835;
        };
      })
    ];
  };

  # The server receives shared developer/admin tools through systemPackages,
  # but not the workstation-only package set. hjem installs its own
  # `programs.*` tools separately into the user profile on both platforms.
  flake.nixosModules.apps = {
    pkgs,
    isPersonal,
    inputs,
    lib,
    ...
  }: let
    inherit (lib.lists) optionals;
    pkgLists = import ./packages.nix {inherit pkgs inputs;};
  in {
    allowedUnfreePackageNames = [
      "claude-code"
      "google-cloud-sdk"
      "dotnet-sdk"
      "antigravity-cli"
    ];

    environment.systemPackages = pkgLists.common ++ optionals isPersonal pkgLists.personal;
  };

  flake.homeModules.apps = {
    pkgs,
    isPersonal,
    inputs,
    lib,
    ...
  }: let
    inherit (lib.lists) optionals;
    pkgLists = import ./packages.nix {inherit pkgs inputs;};
  in {
    packages = pkgLists.common ++ pkgLists.workstation ++ optionals isPersonal pkgLists.personal;
  };
}
