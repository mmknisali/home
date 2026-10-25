{ lib, ... }: {
  services.zapret = {
    enable = lib.mkDefault true;
    params = [
      "--dpi-desync=fake"
      "--dpi-desync-ttl=3"
    ];
  };
}
