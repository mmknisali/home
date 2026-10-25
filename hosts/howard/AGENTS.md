# Howard

This directory is part of the combined flake at the repository root. Read its
README for current build, deployment and live-test instructions. `docs/` is
historical reference from the original standalone Howard repository.

- Keep hardware, boot, users, server services and credential paths host-specific.
- Ali's shell is managed by `../../home/shell.nix`, not the legacy HyDE tree.
- Root and other users retain `/etc/zsh`; initialize the shared Starship only once.
- Keep DPI tunnel exemptions intact; the bypass is on by default, as originally.
- Use locked nixfmt RFC style, deadnix and statix. Do not update pins incidentally.
- Never activate or restart services as part of build-only verification.
