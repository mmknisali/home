{
  inputs,
  lib,
  ...
}:
let
  # Use Clara's packages for exact zsh, Starship and plugin version parity.
  shellPkgs = inputs.home-manager.inputs.nixpkgs.legacyPackages.x86_64-linux;
in
{
  home-manager = {
    useGlobalPkgs = false;
    useUserPackages = true;
    # Preserve pre-existing unmanaged files rather than replacing them silently.
    backupFileExtension = "before-combined-dots";
    users.ali = {
      imports = [ ../../home/shell.nix ];
      _module.args.pkgs = lib.mkForce shellPkgs;
      home.username = "ali";
      home.homeDirectory = "/home/ali";
      # Match Clara's first Home Manager release, not the NixOS state version.
      home.stateVersion = "25.05";
    };
  };
  # zsh's package.shellPath points at /run/current-system/sw (Howard's version).
  # Use an explicit path for both passwd and /etc/shells to select Clara's zsh.
  users.users.ali.shell = "${shellPkgs.zsh}/bin/zsh";
  environment.shells = [ "${shellPkgs.zsh}/bin/zsh" ];
}
