{ username, ... }: {
  # Optional workspace container; op/opc still run on the host.
  # /work is the additional writable bind, not the container's only host access:
  # NixOS exposes the Nix store/daemon socket, and networking and UID space are
  # shared. This is not a hardened sandbox for hostile or unattended code.
  containers.opencode = {
    autoStart = false;
    bindMounts."/work" = {
      hostPath = "/home/${username}/sandbox";
      isReadOnly = false;
    };
    config = { pkgs, ... }: {
      environment.systemPackages = with pkgs; [
        opencode
        git
        cloudflared
        devenv
        direnv
        php
        php.packages.composer
        nodejs
      ];
      # Must match `id -u ${username}` on the host; do not assume this on another
      # installation. Run OpenCode explicitly as agent, not container root.
      users.users.agent = {
        isNormalUser = true;
        uid = 1000;
      };
      system.stateVersion = "25.11";
    };
  };

  # Create the shared sandbox directory so no manual mkdir is needed.
  systemd.tmpfiles.rules = [
    "d /home/${username}/sandbox 0755 ${username} users -"
  ];
}
