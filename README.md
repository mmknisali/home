# Ali's Combined Dots

One flake, two independently pinned NixOS machines. Clara is the laptop; Howard
is the server. Nothing in this repository requires Home Manager activation by hand.

## Layout

```text
flake.nix / flake.lock      host outputs, checks, original input revisions
hosts/clara/               laptop hardware, desktop, Hyprland, home and assets
hosts/howard/              server hardware, GRUB, runner, tunnels, exit routing
home/shell.nix             Clara's shared zsh, direnv, Starship and shell tools
home/starship.toml         byte-identical original Clara prompt (also root on Howard)
modules/shared/            shared NixOS DPI parameters
```

Clara uses its original nixpkgs and Home Manager pins. Howard's system keeps its
own nixpkgs, devenv, lazyvim and Playit graph. Only Ali's new Howard Home Manager
profile and login zsh use Clara's nixpkgs, including the same plugin versions.
Existing credential paths are unchanged; provision those files separately.
Imported host documentation describes the old standalone repositories; use this
README for combined-flake deployment and shell configuration.

## Check And Apply

Run from this repository. Add `--extra-experimental-features 'nix-command flakes'`
to `nix` commands if the invoking machine has not enabled flakes. Stage new files
before evaluating a Git flake. `nix fmt` uses locked nixfmt (RFC style); `nix flake
check` builds formatting, deadnix, statix and the existing desktop asset checks.

```sh
nix flake check
sudo nixos-rebuild build --flake .#clara
sudo nixos-rebuild switch --flake .#clara
```

On Howard, keep an existing SSH session open and arrange console/rollback access.
Build first, test without making it the boot default, verify new SSH connections,
then switch. These are operator instructions, not commands run during preparation.

```sh
sudo nixos-rebuild build --flake .#howard
sudo nixos-rebuild test --flake .#howard
sudo nixos-rebuild switch --flake .#howard
```

Home Manager backs up conflicting Howard files with `.before-combined-dots`.
If that backup already exists, inspect and relocate it yourself before deployment;
do not delete existing shell files blindly. Clara retains its `.backup` policy.

## Howard Routing

Exit-node advertising uses `tailscale set --advertise-exit-node`, not auth-key-only
`extraUpFlags`. IPv4/IPv6 forwarding, loose reverse-path checking and UDP 41641
are configured, without opening every server port to the tailnet. Approve **Use as exit node** for Howard
in the Tailscale admin console, then select Howard on a client. IPv6 Internet
reachability still depends on the WAN/router; the static configuration is IPv4.
WAN router advertisements remain enabled despite IPv6 forwarding. Conntrack is
loaded before sysctl setup so first-packet accounting is enabled for new flows.

`howard.dpiBypass.enable` defaults to `true`, preserving the existing enabled
bypass with narrower rules and tunnel exemptions. `fake`/TTL 3 is
network-dependent, not universally effective. If live tests fail, the exit node
also works with the bypass disabled. Set this in another host module or in
`hosts/howard/exit-node.nix`'s `config`:

```nix
howard.dpiBypass.enable = false;
```

The iptables/ip6tables rules queue the first six original-direction TCP packets
to WAN `enp2s0` ports 80/443 in mangle POSTROUTING, covering local and forwarded
exit-client traffic. This is **before** nat POSTROUTING/exit-node masquerade;
conntrack original-direction accounting is retained through NAT. Fake-packet
mark `0x40000000` and tailscaled bypass mark `0x80000/0xff0000` return immediately.
Inbound replies, SSH port 22, all UDP (including WireGuard 41641 and Playit UDP),
and cloudflared's HTTP/2 TCP or QUIC UDP 7844 are outside the queued traffic.
Only the `cloudflared-staging` and `cloudflared-production` units are owner-exempt:
they still run as `ali` (files stay Ali's) but carry the supplementary group
`cloudflared-tunnel`, matched with `--gid-owner cloudflared-tunnel --suppl-groups`.
Ali's other sockets (GitHub runner jobs, rootless Docker, shells) are queued as
normal. A cloudflared started by hand outside those units is not exempt. Playit
runs as a static `playit` system user instead of `DynamicUser`, and only
`--uid-owner playit` is exempt; dynamic-UID services such as dnscrypt-proxy are
queued as normal. Forwarded packets have no local socket owner, so neither
exemption skips clients. No runtime cgroup lookup is needed before services start.
Assertions keep both units on the exemption, and the `howard-generated` check fails
if the old `--uid-owner ali` or dynamic-UID-range rules return. Queue bypass fails open if no
listener is present, but cannot guarantee safety if nfqws hangs. Exact legacy
unrestricted rules are removed on start/reload; unrelated firewall chains remain.

Only forwarded TCP SYNs crossing `tailscale0` and `enp2s0` get PMTU MSS clamping
in mangle FORWARD, both directions. This respects the tunnel's 1280 MTU without
increasing an existing smaller MSS or modifying local SSH traffic. Ordinary
tailscaled does not install the containerboot-only clamping rule itself.

Clara retains the locked module's original unrestricted TCP 80/443 POSTROUTING
rules and identical `--dpi-desync=fake --dpi-desync-ttl=3` parameters.

## Live Checklist

- Compare Ali and root login/non-login/non-interactive SSH shells on Howard.
- Check `sudo -i` and `su -`: root uses `/etc/zsh`, Ali uses Home Manager's XDG zsh.
- Confirm the shared prompt has no hostname and initializes once per shell.
- Open fresh SSH connections over LAN and Tailscale after test/switch.
- Run `tailscale status`; verify exit approval and client public IPv4/IPv6.
- Test a genuinely DPI-blocked site through an exit client with bypass enabled.
- Verify Playit endpoints, both cloudflared tunnels and the GitHub runner.
- Inspect `iptables -t mangle -S`, `ip6tables -t mangle -S`, and `iptables -t nat -S`;
  `nft list ruleset` shows the iptables-nft compatibility rules on this nixpkgs.
- Confirm the queue's WAN match/counters, `ts-postrouting` masquerade, forwarding
  sysctls, PMTU and transfers larger than the tunnel MTU. Verify rollback access.
