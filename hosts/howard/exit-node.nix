{
  config,
  lib,
  ...
}: let
  cfg = config.howard.dpiBypass;
  # mangle POSTROUTING runs before nat POSTROUTING (including ts-postrouting).
  # Both local and forwarded packets have a routed WAN egress here, pre-SNAT.
  jump = "POSTROUTING -o enp2s0 -p tcp -m multiport --dports 80,443 -j howard-dpi";
  cleanup = ''
    while ip46tables -t mangle -D ${jump} 2>/dev/null; do :; done
    ip46tables -t mangle -F howard-dpi 2>/dev/null || true
    ip46tables -t mangle -X howard-dpi 2>/dev/null || true
  '';
  # Ordinary tailscaled (unlike containerboot) does not install MSS clamping.
  # Clamp only forwarded SYNs crossing the 1280-MTU tunnel; never increase MSS.
  mssRules = [
    "FORWARD -i tailscale0 -o enp2s0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu"
    "FORWARD -i enp2s0 -o tailscale0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu"
  ];
  cleanMss =
    lib.concatMapStringsSep "\n" (rule: ''
      while ip46tables -t mangle -D ${rule} 2>/dev/null; do :; done
    '')
    mssRules;
in {
  options.howard.dpiBypass.enable = lib.mkEnableOption "WAN DPI bypass (opt in only after live tunnel/TTL validation)";

  config = {
    services.tailscale = {
      useRoutingFeatures = "server";
      openFirewall = true;
      # Unlike extraUpFlags, this is applied to an already authenticated node.
      extraSetFlags = ["--advertise-exit-node"];
    };
    networking.firewall = {
      trustedInterfaces = ["tailscale0"];
      checkReversePath = "loose";
    };

    # Arbitrary Playit HTTPS endpoints cannot be distinguished from browsing by
    # port alone. Safe by default: neither nfqws nor its queue rules are enabled.
    services.zapret.enable = cfg.enable;
    services.zapret.configureFirewall = false;
    assertions = [
      {
        assertion = !config.networking.nftables.enable;
        message = "Howard's Docker/fail2ban and DPI rules require the iptables firewall.";
      }
    ];

    # connbytes needs accounting enabled before connections are created.
    boot.kernel.sysctl."net.netfilter.nf_conntrack_acct" = lib.mkIf cfg.enable true;
    networking.firewall.extraCommands =
      cleanMss
      + lib.concatMapStringsSep "\n" (rule: "ip46tables -t mangle -A ${rule}") mssRules
      + "\n"
      + lib.optionalString cfg.enable ''
        ${cleanup}
        ip46tables -t mangle -N howard-dpi
        # nfqws-generated packets and tailscaled control/DERP bypass sockets.
        ip46tables -t mangle -A howard-dpi -m mark --mark 0x40000000/0x40000000 -j RETURN
        ip46tables -t mangle -A howard-dpi -m mark --mark 0x80000/0xff0000 -j RETURN
        # Do not queue replies to inbound connections (SSH included).
        ip46tables -t mangle -A howard-dpi -m conntrack ! --ctdir ORIGINAL -j RETURN
        ip46tables -t mangle -A howard-dpi -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6 -j NFQUEUE --queue-num 200 --queue-bypass
        ip46tables -t mangle -A ${jump}
      '';
    networking.firewall.extraStopCommands = cleanMss + lib.optionalString cfg.enable cleanup;
  };
}
