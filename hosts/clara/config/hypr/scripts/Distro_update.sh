#!/usr/bin/env bash
# NixOS system update
#
# DOTS_DIR points at this dotfiles repository. It defaults to ~/.dotfiles and
# can be overridden with the DOTS_DIR environment variable.
set -euo pipefail

DOTS_DIR="${DOTS_DIR:-$HOME/.dotfiles}"

if [ ! -d "$DOTS_DIR" ]; then
	notify-send "System Update" "Dotfiles not found at $DOTS_DIR (set DOTS_DIR)" || true
	exit 1
fi

notify-send "System Update" "Building NixOS configuration..." || true
# The terminal's shell expands positional arguments, not the launching shell.
# shellcheck disable=SC2016
exec kitty --hold bash -c '
  if sudo nixos-rebuild switch --flake "path:$1#clara"; then
    printf "\nRebuild completed successfully.\n"
  else
    status=$?
    printf "\nRebuild failed (exit %s).\n" "$status" >&2
    exit "$status"
  fi
' dots-rebuild "$DOTS_DIR"
