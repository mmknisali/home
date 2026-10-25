{
  inputs,
  pkgs,
  ...
}:
{
  environment.systemPackages = with pkgs; [
    vim
    wget
    git
    kitty
    rofi
    playerctl
    wlogout
    inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.twilight
    inputs.rose-pine-hyprcursor.packages.${pkgs.stdenv.hostPlatform.system}.default
    eza
    spotify
    kdePackages.dolphin
    docker-compose
    bat
    (inputs.pixie-sddm.packages.${pkgs.stdenv.hostPlatform.system}.pixie-sddm.override {
      # The theme coerces paths to strings: copy individual assets so unrelated
      # flake edits/formatting do not rebuild the theme or capture the whole repo.
      background = builtins.path { path = ./wallpapers/winter-16.png; };
      avatar = builtins.path { path = ./wallpapers/profile.jpeg; };
    })
    freshfetch
    brightnessctl
    hyprshot
    hyprpicker
    grim
    slurp
    btop
    pwvucontrol
    networkmanagerapplet
    nwg-look
    kdePackages.qtstyleplugin-kvantum
    poweralertd
    libnotify
    jq
    python3
    cava
    libimobiledevice
    mangohud
    # Launched from the waybar modules (see config/waybar/configs/[TOP] Everforest)
    gnome-system-monitor
    baobab
    nvtopPackages.intel
  ];
}
