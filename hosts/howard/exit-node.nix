{
  config,
  lib,
  ...
}:
let
  cfg = config.howard.dpiBypass;
  tunnelGroup = "cloudflared-tunnel";
  tunnelUnits = [
    "cloudflared-staging"
    "cloudflared-production"
  ];
  # mangle POSTROUTING runs before nat POSTROUTING (including ts-postrouting).
  # Both local and forwarded packets have a routed WAN egress here, pre-SNAT.
  jump = "POSTROUTING -o enp2s0 -p tcp -m multiport --dports 80,443 -j howard-dpi";
  cleanup = ''
    for tool in iptables ip6tables; do
      while "$tool" -w -t mangle -D ${jump} 2>/dev/null; do :; done
      "$tool" -w -t mangle -F howard-dpi 2>/dev/null || true
      "$tool" -w -t mangle -X howard-dpi 2>/dev/null || true
    done
  '';
  # The original zapret module never removed its unrestricted hooks. Remove
  # only those exact rules, or they would silently bypass the new exemptions.
  cleanLegacy = ''
    for tool in iptables ip6tables; do
      for port in 80 443; do
        while "$tool" -w -t mangle -D POSTROUTING -p tcp --dport "$port" -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6 -m mark ! --mark 0x40000000/0x40000000 -j NFQUEUE --queue-num 200 --queue-bypass 2>/dev/null; do :; done
      done
    done
  '';
  # Ordinary tailscaled (unlike containerboot) does not install MSS clamping.
  # Clamp only forwarded SYNs crossing the 1280-MTU tunnel; never increase MSS.
  mssRules = [
    "FORWARD -i tailscale0 -o enp2s0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu"
    "FORWARD -i enp2s0 -o tailscale0 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu"
  ];
  cleanMss = ''
    for tool in iptables ip6tables; do
      ${lib.concatMapStringsSep "\n" (rule: ''
        while "$tool" -w -t mangle -D ${rule} 2>/dev/null; do :; done
      '') mssRules}
    done
  '';
in
{
  options.howard.dpiBypass.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Enable WAN DPI bypass; disable if live network/TTL tests fail.";
  };

  config = {
    services.tailscale = {
      useRoutingFeatures = "server";
      openFirewall = true;
      # Unlike extraUpFlags, this is applied to an already authenticated node.
      extraSetFlags = [ "--advertise-exit-node" ];
    };
    networking.firewall = {
      # The locked iptables firewall filters INPUT only, not FORWARD. Do not
      # trust all tailnet input just to route exit-node packets.
      checkReversePath = "loose";
    };
    # Forwarding must not suppress the WAN's previously automatic IPv6 RAs.
    systemd.network.networks."10-eth0".networkConfig.IPv6AcceptRA = true;

    services.zapret.enable = cfg.enable;
    services.zapret.configureFirewall = false;
    assertions = [
      {
        assertion = !config.networking.nftables.enable;
        message = "Howard's Docker/fail2ban and DPI rules require the iptables firewall.";
      }
      {
        assertion =
          !config.services.playit.enable || !config.systemd.services.playit.serviceConfig.DynamicUser;
        message = "Playit must run as the static playit user that the DPI rules exempt.";
      }
    ]
    ++ map (unit: {
      assertion = builtins.elem tunnelGroup (
        config.systemd.services.${unit}.serviceConfig.SupplementaryGroups or [ ]
      );
      message = "${unit} must carry the ${tunnelGroup} group that the DPI rules exempt.";
    }) tunnelUnits;

    # Tunnel units keep User=ali/Group=users, so their files stay ali's; the
    # extra group only marks their sockets. systemd sets supplementary groups
    # before it enters the PrivateUsers=true namespace, and xt_owner compares the
    # socket's host (init-namespace) gids, so the match is unaffected by it.
    # Playit gets a static account instead of DynamicUser; systemd moves the
    # existing /var/log/private/playit back to /var/log/playit and chowns it.
    users.groups = {
      cloudflared-tunnel = { };
      playit = lib.mkIf config.services.playit.enable { };
    };
    users.users = lib.mkIf config.services.playit.enable {
      playit = {
        isSystemUser = true;
        group = "playit";
      };
    };
    systemd.services = lib.mkMerge [
      (lib.genAttrs tunnelUnits (_: {
        serviceConfig.SupplementaryGroups = [ tunnelGroup ];
      }))
      (lib.mkIf config.services.playit.enable {
        playit.serviceConfig = {
          DynamicUser = lib.mkForce false;
          User = "playit";
          Group = "playit";
        };
      })
    ];

    # connbytes needs accounting enabled before connections are created.
    boot.kernelModules = lib.mkIf cfg.enable [ "nf_conntrack" ];
    boot.kernel.sysctl."net.netfilter.nf_conntrack_acct" = lib.mkIf cfg.enable true;
    networking.firewall.extraCommands =
      cleanLegacy
      + cleanup
      + cleanMss
      + ''
        for tool in iptables ip6tables; do
          ${lib.concatMapStringsSep "\n" (rule: ''"$tool" -w -t mangle -A ${rule}'') mssRules}
          ${lib.optionalString cfg.enable ''
            "$tool" -w -t mangle -N howard-dpi
            # nfqws default mark (verified in desync.h) and tailscaled sockets.
            "$tool" -w -t mangle -A howard-dpi -m mark --mark 0x40000000/0x40000000 -j RETURN
            "$tool" -w -t mangle -A howard-dpi -m mark --mark 0x80000/0xff0000 -j RETURN
            # Only the two cloudflared tunnel units carry this supplementary
            # group (they still run as ali). Owner matches never exempt
            # forwarded exit-client traffic, which has no local socket.
            "$tool" -w -t mangle -A howard-dpi -m owner --gid-owner ${tunnelGroup} --suppl-groups -j RETURN
            ${lib.optionalString config.services.playit.enable ''
              # Playit runs as a static user (below), so only playitd is exempt;
              # a dynamic-UID range would also exempt dnscrypt-proxy and others.
              "$tool" -w -t mangle -A howard-dpi -m owner --uid-owner playit -j RETURN
            ''}
            # Do not queue replies to inbound connections (SSH included).
            "$tool" -w -t mangle -A howard-dpi -m conntrack ! --ctdir ORIGINAL -j RETURN
            "$tool" -w -t mangle -A howard-dpi -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6 -j NFQUEUE --queue-num ${toString config.services.zapret.qnum} --queue-bypass
            "$tool" -w -t mangle -A ${jump}
          ''}
        done
      '';
    # Unconditional cleanup also handles reloads that turn the bypass off.
    networking.firewall.extraStopCommands = cleanMss + cleanup + cleanLegacy;
  };
}
