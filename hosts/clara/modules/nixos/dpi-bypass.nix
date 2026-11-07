{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.zapret;
  tools = [ "iptables" ] ++ lib.optional config.networking.enableIPv6 "ip6tables";
  hostlist = pkgs.writeText "clara-dpi-hosts" (
    lib.concatStringsSep "\n" config.clara.dpiBypass.domains + "\n"
  );
  jumps = [
    "OUTPUT -p tcp -m multiport --dports 80,443 -j clara-dpi"
    "OUTPUT -p udp --dport 443 -j clara-dpi"
  ];
  cleanup = ''
    # IPv6-disabled configurations intentionally have one tool.
    # shellcheck disable=SC2043
    for tool in ${lib.escapeShellArgs tools}; do
      ${lib.concatMapStringsSep "\n" (jump: ''
        while "$tool" -w -t mangle -D ${jump} 2>/dev/null; do :; done
      '') jumps}
      "$tool" -w -t mangle -F clara-dpi 2>/dev/null || true
      "$tool" -w -t mangle -X clara-dpi 2>/dev/null || true
      # Remove only the exact hooks installed by the previous pinned module.
      for port in 80 443; do
        while "$tool" -w -t mangle -D POSTROUTING -p tcp --dport "$port" -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6 -m mark ! --mark 0x40000000/0x40000000 -j NFQUEUE --queue-num 200 --queue-bypass 2>/dev/null; do :; done
      done
    done
  '';
in
{
  options.clara.dpiBypass.domains = lib.mkOption {
    type = lib.types.nonEmptyListOf lib.types.str;
    default = [
      "discord.com"
      "discord.gg"
      "discordapp.com"
      "discordapp.net"
      "discord.media"
    ];
    description = "Domains to process with Clara's TCP and QUIC DPI profiles; subdomains are included.";
  };

  config = {
    services.zapret = {
      enable = lib.mkDefault true;
      configureFirewall = false;
      udpSupport = true;
      udpPorts = [ "443" ];
      params = [
        "--dpi-desync-fwmark=0x40000000"
        "--filter-tcp=80"
        "--filter-l7=http"
        "--hostlist=${hostlist}"
        "--dpi-desync=multisplit"
        "--dpi-desync-split-pos=1,midsld"
        "--new"
        # Measured with Discord over TLS 1.2 and 1.3; keep HTTP and QUIC separate.
        "--filter-tcp=443"
        "--filter-l7=tls"
        "--hostlist=${hostlist}"
        "--dpi-desync=fake,multidisorder"
        "--dpi-desync-fooling=md5sig"
        "--dpi-desync-split-pos=1,midsld"
        "--new"
        "--filter-udp=443"
        "--filter-l7=quic"
        "--hostlist=${hostlist}"
        "--dpi-desync=fake"
        "--dpi-desync-repeats=6"
      ];
    };

    assertions = lib.mkIf cfg.enable [
      {
        assertion = config.networking.firewall.enable && config.networking.firewall.backend == "iptables";
        message = "Clara's DPI rules require the enabled iptables firewall.";
      }
      {
        # The upstream module appends these lists only to the last --new profile.
        assertion = cfg.whitelist == [ ] && cfg.blacklist == [ ];
        message = "Use clara.dpiBypass.domains to scope both DPI profiles, not zapret.whitelist/blacklist.";
      }
    ];

    boot.kernelModules = lib.mkIf cfg.enable [ "nf_conntrack" ];
    boot.kernel.sysctl."net.netfilter.nf_conntrack_acct" = lib.mkIf cfg.enable true;
    systemd.services.zapret = lib.mkIf cfg.enable {
      after = [ "firewall.service" ];
    };

    # Keep cleanup active when disabling Zapret, including enabled -> disabled reloads.
    networking.firewall.extraStopCommands = cleanup;
    networking.firewall.extraCommands =
      cleanup
      + lib.optionalString cfg.enable ''
        # IPv6-disabled configurations intentionally have one tool.
        # shellcheck disable=SC2043
        for tool in ${lib.escapeShellArgs tools}; do
          "$tool" -w -t mangle -N clara-dpi
          "$tool" -w -t mangle -A clara-dpi -m mark --mark 0x40000000/0x40000000 -j RETURN
          "$tool" -w -t mangle -A clara-dpi -m mark --mark 0x80000/0xff0000 -j RETURN
          for interface in lo tailscale0 'tun+' 'wg+'; do
            "$tool" -w -t mangle -A clara-dpi -o "$interface" -j RETURN
          done
          "$tool" -w -t mangle -A clara-dpi -m addrtype ! --dst-type UNICAST -j RETURN
          if [ "$tool" = iptables ]; then
            for destination in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4 240.0.0.0/4; do
              "$tool" -w -t mangle -A clara-dpi -d "$destination" -j RETURN
            done
          else
            for destination in ::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8; do
              "$tool" -w -t mangle -A clara-dpi -d "$destination" -j RETURN
            done
          fi
          "$tool" -w -t mangle -A clara-dpi -m conntrack --ctdir ORIGINAL -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:12 -j NFQUEUE --queue-num ${toString cfg.qnum} --queue-bypass
          ${lib.concatMapStringsSep "\n" (jump: ''"$tool" -w -t mangle -A ${jump}'') jumps}
        done
      '';
  };
}
