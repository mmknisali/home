{
  lib,
  pkgs,
  ...
}:
{
  # Retain Howard's other system-shell integrations, with the shared settings.
  # The forced zsh hook below replaces the NixOS hook rather than adding to it.
  programs.starship.enable = true;
  programs.starship.settings = builtins.fromTOML (builtins.readFile ../../../../home/starship.toml);
  # Ali initializes Starship in Home Manager; all other users initialize it once
  # in /etc/zshrc. terminal.zsh sets HYDE_ZSH_PROMPT=0 to disable HyDE's loader.
  programs.zsh.promptInit = lib.mkForce ''
    if [[ $USERNAME != ali ]]; then
      export STARSHIP_CONFIG=/etc/starship.toml
      eval "$(${pkgs.starship}/bin/starship init zsh)"
    fi
  '';
  environment.etc."starship.toml".source = ../../../../home/starship.toml;
}
