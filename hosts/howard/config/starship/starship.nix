{
  lib,
  pkgs,
  ...
}: {
  # Ali initializes Starship in Home Manager; all other users initialize it once
  # in /etc/zshrc. HyDE's independent prompt loader is disabled below.
  programs.zsh.promptInit = lib.mkForce ''
    export STARSHIP_CONFIG=/etc/starship.toml
    if [[ $USERNAME != ali ]]; then
      eval "$(${pkgs.starship}/bin/starship init zsh)"
    fi
  '';
  environment.etc."starship.toml".source = ../../../../shared/starship.toml;
}
