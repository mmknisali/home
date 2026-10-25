{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:
{
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    dotDir = "${config.xdg.configHome}/zsh";
    history = {
      path = "${config.xdg.stateHome}/zsh/history";
      size = 10000;
      save = 10000;
      append = true;
      share = true;
      ignoreSpace = true;
      ignoreAllDups = true;
    };
    historySubstringSearch.enable = true;
    shellAliases = {
      c = "clear";
      l = "eza -lh --icons=auto";
      ls = "eza -1 --icons=auto";
      ll = "eza -lha --icons=auto --sort=name --group-directories-first";
      ld = "eza -lhD --icons=auto";
      lt = "eza --icons=auto --tree";
      ".." = "cd ..";
      "..." = "cd ../..";
      ".3" = "cd ../../..";
      ".4" = "cd ../../../..";
      ".5" = "cd ../../../../..";
      gs = "git status";
      ga = "git add";
      gc = "git commit -m";
      gp = "git push";
      gl = "git log --oneline -10";
      gd = "git diff | bat";
      gb = "git branch";
      gco = "git checkout";
      gcl = "git clone";
      gf = "git fetch";
      gm = "git merge";
      gr = "git rebase";
      gst = "git stash";
      gstp = "git stash pop";
      gstl = "git stash list";
      cat = "bat";
      op = "opencode";
      opc = "opencode --continue";
    };
    # Keep the original order: Starship and direnv hooks, then Clara's init.
    initContent = lib.mkOrder 1001 ''
      if [[ -x "$HOME/.linuxbrew/bin/brew" ]]; then
        eval "$("$HOME/.linuxbrew/bin/brew" shellenv zsh)"
      elif [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
        eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv zsh)"
      elif command -v brew >/dev/null 2>&1; then
        eval "$(brew shellenv zsh)"
      fi

      # The marker is shared by terminals in the same login session, but is
      # naturally different after a logout/reboot. mkdir makes the claim atomic.
      session_id="''${XDG_SESSION_ID:-''${HYPRLAND_INSTANCE_SIGNATURE:-}}"
      if [[ -n "''${XDG_RUNTIME_DIR:-}" && -n "$session_id" ]] \
        && command -v freshfetch >/dev/null 2>&1 \
        && mkdir "$XDG_RUNTIME_DIR/freshfetch-$session_id" 2>/dev/null; then
        freshfetch
      fi
    '';
  };

  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.opencode/bin"
    "$HOME/.spicetify"
  ];
  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };

  # Avoid changing Clara's package profile: these tools are already system-wide.
  home.packages =
    builtins.filter (package: !(builtins.elem package osConfig.environment.systemPackages))
      (
        with pkgs;
        [
          eza
          bat
          freshfetch
        ]
      );
  programs.direnv.enable = true;
  programs.starship.enable = true;
  home.file.".config/starship.toml".source = ./starship.toml;
}
