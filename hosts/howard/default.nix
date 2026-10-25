{
  pkgs,
  inputs,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ./config/starship/starship.nix
    ./config/zsh/zsh.nix
    ./github.nix
    ../../modules/shared/dpi-bypass.nix
  ];

  hydeZsh = {
    enable = true;
    source = ./config/zsh;
  };

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "nodev";
  boot.loader.grub.efiSupport = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.grub.useOSProber = true;

  networking.hostName = "howard";
  networking.firewall.enable = true;
  networking.firewall.allowedTCPPorts = [
    22
    25565
    8000
    5173
    8080
    8443
    2022
    3000
  ];
  networking.firewall.allowedUDPPorts = [
    51820
    25565
  ]; # Tailscale; Minecraft

  # Static IP configuration
  systemd.network = {
    enable = true;
    networks."10-eth0" = {
      matchConfig.Name = "enp2s0";
      networkConfig = {
        Address = "192.168.1.10/24";
        Gateway = "192.168.1.1";
        DNS = [
          "192.168.1.1"
          "1.1.1.1"
          "8.8.8.8"
        ];
      };
    };
  };

  services.playit = {
    enable = true;
    secretPath = "/etc/playit/playit.toml";
  };

  # Disable DHCP since we're using static IP with systemd.network
  networking.useDHCP = false;
  networking.useNetworkd = true;
  # SSH server configuration
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "yes";
      PasswordAuthentication = true;
      KbdInteractiveAuthentication = false;
    };
    # Allow root SSH with key only
    extraConfig = ''
      Match User root
        PermitRootLogin yes
        PubkeyAuthentication yes
        PasswordAuthentication yes 
    '';
  };

  # Tailscale - FIXED: use extraUpFlags instead of settings
  services.tailscale = {
    enable = true;
    extraUpFlags = [
      "--accept-dns=true"
      "--accept-routes=true"
    ];
  };

  virtualisation.docker.enable = true;
  # Optional: Enable rootless mode instead for better security
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
  };
  # User configuration
  users.users.ali = {
    isNormalUser = true;
    description = "Ali";
    extraGroups = [
      "wheel"
      "networkmanager"
      "docker"
    ];
    openssh.authorizedKeys.keyFiles = [ ./keys ];
  };

  users.users.root = {
    openssh.authorizedKeys.keyFiles = [ ./keys ];
  };

  users.users.root.shell = pkgs.zsh;

  # Environment
  environment = {
    variables = {
      EDITOR = "nvim";
    };
  };

  # Packages
  environment.systemPackages = with pkgs; [
    # Core utils
    git
    curl
    wget
    htop
    tmux
    tree

    # Shell enhancements
    zsh
    starship
    direnv
    eza

    # Editor
    neovim

    # System info
    fastfetch

    #screensaver
    cmatrix

    # Networking
    iputils
    iproute2
    tcpdump
    nmap
    nettools

    # Development/Deployment stack
    rsync
    inputs.devenv.packages.x86_64-linux.default

    # Compression
    unzip
    zip
    coreutils
    gzip
    bzip2
    xz

    # Build tools
    gcc
    gnumake
    cmake
    pkg-config

    # GitHub CLI
    gh

    # Tailscale (should auto-install via service, but ensuring package)
    tailscale
    cloudflared
  ];

  # Configure zsh as default shell for user
  users.defaultUserShell = pkgs.zsh;

  # System state version - FIXED: Added to suppress warning
  system.stateVersion = "25.11";

  # Timezone
  time.timeZone = "America/New_York";

  # Locale
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_TIME = "en_US.UTF-8";
  };

  # Console font
  console.font = "Lat15-Fixed16";

  # Nix configuration
  nix = {
    package = pkgs.nix;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 7d";
    };
  };

  # dns bypass
  networking.nameservers = [
    "127.0.0.1"
    "::1"
  ];
  networking.networkmanager.dns = "none";
  services.dnscrypt-proxy = {
    enable = true;
    settings = {
      ipv6_servers = false;
      require_dnssec = false;
      listen_addresses = [
        "127.0.0.1:53"
        "[::1]:53"
      ];
      sources.public-resolvers = {
        urls = [
          "https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/public-resolvers.md"
          "https://download.dnscrypt.info/resolvers-list/v3/public-resolvers.md"
        ];
        cache_file = "/var/cache/dnscrypt-proxy/public-resolvers.md";
        minisign_key = "RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3";
      };
    };
  };
  #Zapret DPI bypass

  # Systemd tmpfiles
  systemd.tmpfiles.rules = [
    "d /tmp 1777 root root -"
    "d /var/www 755 ali ali -"
    "d /var/www/backend 755 ali ali -"
    "d /var/www/teacherspanel 755 ali ali -"
    "d /var/www/flutter-builds 755 ali ali -"
    "d /var/log 755 root root -"
  ];

  # Automatic upgrades (optional - disabled by default)
  # system.autoUpgrade.enable = true;
  # system.autoUpgrade.flags = [ "--flake" ".#howard" ];

  # Power management
  services.tlp = {
    enable = true;
    settings = {
      CPU_SCALING_GOVERNOR_ON_AC = "performance";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
    };
  };

  # Firmware updates
  services.fwupd.enable = true;

  # Fail2ban - rate limiting for SSH (journald backend, iptables firewall)
  services.fail2ban = {
    enable = true;
    maxretry = 5;
    bantime = "24h";
    banaction = "iptables-multiport";
    bantime-increment = {
      enable = true;
      overalljails = true;
      maxtime = "168h";
    };
    jails.sshd.settings = {
      enabled = true;
      backend = "systemd";
      banaction = "iptables-multiport";
    };
  };

  # Sudo configuration
  security.sudo.wheelNeedsPassword = false;

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Generate hardware-configuration.nix on first install
  # This will be auto-generated by nixos-install
}
