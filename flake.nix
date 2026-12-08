{
  description = "Clara laptop and Howard server";

  nixConfig = {
    extra-substituters = [ "https://playit-nixos-module.cachix.org" ];
    extra-trusted-public-keys = [
      "playit-nixos-module.cachix.org-1:22hBXWXBbd/7o1cOnh+p0hpFUVk9lPdRLX3p5YSfRz4="
    ];
  };

  inputs = {
    nixpkgs-howard.url = "nixpkgs/nixpkgs-unstable";
    lazyvim-howard.url = "github:pfassina/lazyvim-nix";
    devenv.url = "github:cachix/devenv/9e5c17caf0ead1bb29d430d4c0a26a77bc5d374b";
    playit-nixos-module.url = "github:pedorich-n/playit-nixos-module";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lazyvim = {
      url = "github:pfassina/lazyvim-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    rose-pine-hyprcursor = {
      url = "github:ndom91/rose-pine-hyprcursor";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pixie-sddm = {
      url = "github:xCaptaiN09/pixie-sddm";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      username = "ali";
      hostName = "Clara";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs) lib;

      # Cover every tracked Nix module, including both hardware configurations.
      nixFiles = [
        ./flake.nix
      ]
      ++ builtins.filter (file: lib.hasSuffix ".nix" (toString file)) (
        lib.filesystem.listFilesRecursive ./hosts
        ++ lib.filesystem.listFilesRecursive ./modules
        ++ lib.filesystem.listFilesRecursive ./home
      );
      nixArgs = lib.escapeShellArgs (map (file: "${file}") nixFiles);
      bashFiles = "${./hosts/clara/config/hypr}/scripts/*.sh ${./hosts/clara/config/hypr}/UserScripts/*.sh ${./hosts/clara/config/hyprlock}/scripts/*.sh";
      zshFiles = "${./hosts/clara/scripts}/cliphist.sh ${./hosts/clara/scripts}/zen-*";
      waybarFiles = "${./hosts/clara/config/waybar}/config ${./hosts/clara/config/waybar}/Modules* ${./hosts/clara/config/waybar}/UserModules ${./hosts/clara/config/waybar}/configs/*";
      howard = inputs.self.nixosConfigurations.howard.config;
      # Extract only the generated script, never execute firewall/activation code.
      firewallStart = lib.removePrefix "@" (
        builtins.head (lib.splitString " " howard.systemd.services.firewall.serviceConfig.ExecStart)
      );
    in
    {
      nixosConfigurations.clara = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          ./hosts/clara/configuration.nix
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              users.${username} = import ./hosts/clara/home.nix;
              backupFileExtension = "backup";
              extraSpecialArgs = { inherit inputs username; };
            };
          }
        ];
        specialArgs = { inherit inputs username hostName; };
      };

      nixosConfigurations.howard = inputs.nixpkgs-howard.lib.nixosSystem {
        inherit system;
        specialArgs.inputs = inputs // {
          nixpkgs = inputs.nixpkgs-howard;
          lazyvim = inputs.lazyvim-howard;
        };
        modules = [
          ./hosts/howard
          inputs.playit-nixos-module.nixosModules.default
          home-manager.nixosModules.home-manager
          ./hosts/howard/home-manager.nix
          ./hosts/howard/exit-node.nix
        ];
      };

      formatter.${system} = pkgs.nixfmt-rfc-style;

      checks.${system} = {
        howard-generated =
          assert howard.users.users.ali.shell == "${pkgs.zsh}/bin/zsh";
          assert builtins.elem howard.users.users.ali.shell (
            lib.splitString "\n" howard.environment.etc.shells.text
          );
          assert !(builtins.elem "tailscale0" howard.networking.firewall.trustedInterfaces);
          assert howard.home-manager.users.ali.home.stateVersion == "25.05";
          pkgs.runCommand "check-howard-generated" { } ''
            ${pkgs.zsh}/bin/zsh -n ${howard.environment.etc.zshenv.source}
            ${pkgs.zsh}/bin/zsh -n ${howard.environment.etc.zshrc.source}
            ${pkgs.zsh}/bin/zsh -n ${howard.home-manager.users.ali.home-files}/.zshenv
            ${pkgs.zsh}/bin/zsh -n ${howard.home-manager.users.ali.home-files}/.config/zsh/.zshenv
            ${pkgs.zsh}/bin/zsh -n ${howard.home-manager.users.ali.home-files}/.config/zsh/.zshrc
            for file in ${./hosts/howard/config/zsh}/.zshenv ${./hosts/howard/config/zsh}/.zshrc \
              ${./hosts/howard/config/zsh}/*.zsh ${./hosts/howard/config/zsh}/conf.d/*.zsh \
              ${./hosts/howard/config/zsh}/conf.d/hyde/*.zsh ${./hosts/howard/config/zsh}/functions/*.zsh \
              ${./hosts/howard/config/zsh}/completions/*.zsh; do
              ${pkgs.zsh}/bin/zsh -n "$file"
            done
            ${pkgs.bash}/bin/bash -n ${firewallStart}
            # Narrow DPI exemptions only: the howard-dpi owner rules must be exactly
            # the cloudflared group and playit user, so the old --uid-owner ali and
            # dynamic-UID-range rules (or any other owner exemption) fail the check.
            grep -F -- '-A howard-dpi -m owner' ${firewallStart} > "$TMPDIR/owner-rules"
            grep -qE -- '--gid-owner cloudflared-tunnel --suppl-groups -j RETURN$' "$TMPDIR/owner-rules"
            grep -qE -- '--uid-owner playit -j RETURN$' "$TMPDIR/owner-rules"
            if grep -vE -- '--gid-owner cloudflared-tunnel --suppl-groups -j RETURN$|--uid-owner playit -j RETURN$' "$TMPDIR/owner-rules"; then
              echo "unexpected DPI owner exemption in the firewall script" >&2
              exit 1
            fi
            # Building the unit validates rendering without starting nfqws.
            test -f ${howard.systemd.units."zapret.service".unit}/zapret.service
            touch "$out"
          '';

        formatting = pkgs.runCommand "check-nix-formatting" { } ''
          ${pkgs.nixfmt-rfc-style}/bin/nixfmt --check ${nixArgs}
          touch "$out"
        '';

        shell-syntax = pkgs.runCommand "check-shell-syntax" { } ''
          for file in ${bashFiles}; do
            ${pkgs.bash}/bin/bash -n "$file"
          done
          for file in ${zshFiles}; do
            ${pkgs.zsh}/bin/zsh -n "$file"
          done
          export PYTHONPYCACHEPREFIX="$TMPDIR/pycache"
          ${pkgs.python3}/bin/python3 -m py_compile ${./hosts/clara/config/hypr}/UserScripts/*.py ${./hosts/clara/config/hypr}/scripts/*.py ${./hosts/clara/scripts}/*.py
          PATH="${pkgs.jq}/bin:$PATH" DOTS_SCRIPT_ROOT=${./hosts/clara/scripts} DOTS_HYPR_ROOT=${./hosts/clara/config/hypr} DOTS_WAYBAR_ROOT=${./hosts/clara/config/waybar} \
            ${pkgs.python3}/bin/python3 ${./hosts/clara/tests/test-scripts.py}
          touch "$out"
        '';

        # Hyprland 0.56 embeds Lua 5.5, so the config has to be valid 5.5.
        lua-syntax = pkgs.runCommand "check-hypr-lua-syntax" { } ''
          for file in ${./hosts/clara/config/hypr}/*.lua; do
            ${pkgs.lua5_5}/bin/luac -p "$file"
          done
          touch "$out"
        '';

        waybar-json = pkgs.runCommand "check-waybar-json" { } ''
          ${pkgs.python3}/bin/python3 ${./hosts/clara/scripts/jsonc-check.py} ${waybarFiles}
          touch "$out"
        '';

        rofi-rasi = pkgs.runCommand "check-rofi-rasi" { } ''
          export HOME="$TMPDIR/rofi-home"
          mkdir -p "$HOME/.config"
          ln -s ${./hosts/clara/config/rofi} "$HOME/.config/rofi"
          for file in ${./hosts/clara/config/rofi}/*.rasi ${./hosts/clara/config/rofi}/themes/*.rasi; do
            if ! ${pkgs.rofi}/bin/rofi -no-config -theme "$file" -dump-theme > theme.out 2> theme.err; then
              cat theme.err >&2
              exit 1
            fi
            if grep -E 'Failed to parse|configuration failed|needs to be set' theme.err; then
              echo "rofi failed to validate $file" >&2
              exit 1
            fi
          done
          DOTS_ROFI_BIN=${pkgs.rofi}/bin/rofi DOTS_ROFI_ROOT=${./hosts/clara/config/rofi} \
            ${pkgs.python3}/bin/python3 ${./hosts/clara/tests/test-rofi.py}
          touch "$out"
        '';

        statix = pkgs.runCommand "check-statix" { } ''
          for file in ${nixArgs}; do
            ${pkgs.statix}/bin/statix check --config ${./statix.toml} "$file"
          done
          touch "$out"
        '';
        deadnix = pkgs.runCommand "check-deadnix" { } ''
          ${pkgs.deadnix}/bin/deadnix --fail ${nixArgs}
          touch "$out"
        '';
        shellcheck = pkgs.runCommand "check-shellcheck" { } ''
          ${pkgs.shellcheck}/bin/shellcheck ${bashFiles}
          touch "$out"
        '';
        luacheck = pkgs.runCommand "check-luacheck" { } ''
          ${pkgs.luaPackages.luacheck}/bin/luacheck --config ${./.luacheckrc} ${./hosts/clara/config/hypr}/*.lua
          touch "$out"
        '';
      };
    };
}
