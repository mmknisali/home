{
  # Enable the GNOME Desktop Environment with GDM.
  services.displayManager.gdm = {
    enable = true;
    # Keep Howard awake as a server while idle at the login screen.
    autoSuspend = false;
  };
  services.desktopManager.gnome.enable = true;

  # GNOME enables power-profiles-daemon and NetworkManager by default; disable
  # both so Howard keeps its existing TLP and static systemd-networkd setup.
  services.power-profiles-daemon.enable = false;
  networking.networkmanager.enable = false;

  hardware.graphics.enable = true;

  services.pulseaudio.enable = false;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };
}
