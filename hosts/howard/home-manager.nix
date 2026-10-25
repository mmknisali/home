{
  inputs,
  lib,
  ...
}: let
  # Use Clara's packages for exact zsh, Starship and plugin version parity.
  shellPkgs = inputs.home-manager.inputs.nixpkgs.legacyPackages.x86_64-linux;
in {
  home-manager = {
    useGlobalPkgs = false;
    useUserPackages = true;
    # Preserve pre-existing unmanaged files rather than replacing them silently.
    backupFileExtension = "before-combined-dots";
    users.ali = {
      imports = [../../modules/home/shell.nix];
      _module.args.pkgs = lib.mkForce shellPkgs;
      home.username = "ali";
      home.homeDirectory = "/home/ali";
      home.stateVersion = "25.05";
    };
  };
  users.users.ali.shell = shellPkgs.zsh;
  environment.shells = [shellPkgs.zsh];
}
