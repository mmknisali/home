{
  config,
  lib,
  ...
}: {
  options = {
    hydeZsh = {
      enable = lib.mkEnableOption "Enable HyDE zsh configuration";
      source = lib.mkOption {
        type = lib.types.path;
        description = "Path to the zsh configuration directory";
      };
    };
  };

  config = lib.mkIf config.hydeZsh.enable {
    environment.etc."zsh".source = config.hydeZsh.source;

    programs.zsh = {
      enable = true;
      promptInit = lib.mkDefault "";
      # /etc/zshenv runs after set-environment but before $ZDOTDIR/.zshenv.
      # Re-route inherited ZDOTDIR on every new shell, including su/sudo/SSH.
      shellInit = ''
        if [[ $USERNAME == ali ]]; then
          unset ZDOTDIR
        else
          export ZDOTDIR=/etc/zsh
        fi
      '';
    };
  };
}
