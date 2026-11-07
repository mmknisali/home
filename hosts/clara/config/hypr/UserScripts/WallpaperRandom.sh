#!/usr/bin/env bash
set -euo pipefail

# Set a random wallpaper
wall_dir=~/Pictures/wallpapers
[ -d "$wall_dir" ] || exit 1
wall=$(find "$wall_dir" -maxdepth 1 -type f -print0 | shuf -z -n1 | tr '\0' '\n')
[ -n "$wall" ] || exit 0
monitors=$(hyprctl -j monitors | jq -er '.[].name')
while IFS= read -r monitor; do
  hyprctl hyprpaper wallpaper "$monitor,$wall"
done <<< "$monitors"
