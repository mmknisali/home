#!/usr/bin/env bash
# Update flake inputs
#
# DOTS_DIR points at this dotfiles repository. It defaults to ~/.dotfiles and
# can be overridden with the DOTS_DIR environment variable.
set -euo pipefail

DOTS_DIR="${DOTS_DIR:-$HOME/.dotfiles}"

if [ ! -d "$DOTS_DIR" ]; then
	notify-send "Flake Update" "Dotfiles not found at $DOTS_DIR (set DOTS_DIR)" || true
	exit 1
fi

notify-send "Checking for updates..." "Running nix flake update..." || true
if (cd -- "$DOTS_DIR" && nix flake update); then
	notify-send "Inputs updated" "Rebuild from $DOTS_DIR with: sudo nixos-rebuild switch --flake path:.#clara" || true
else
	status=$?
	notify-send --urgency=critical "Flake update failed" "nix flake update exited with status $status" || true
	exit "$status"
fi
