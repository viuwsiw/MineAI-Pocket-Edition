#!/usr/bin/env bash
set -euo pipefail

output="${1:?Provide an absolute path for VoxelFoundry.ipa}"
team_id="${APPLE_TEAM_ID:-AAAAAAAAAA}"
bundle_id="${IOS_BUNDLE_ID:-org.voxelfoundry.game}"
[[ "$team_id" =~ ^[A-Z0-9]{10}$ ]]
[[ "$bundle_id" =~ ^[a-zA-Z0-9.-]+$ ]]
root="$(cd "$(dirname "$0")/.." && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

cp -R "$root/engine" "$root/main.tscn" "$root/project.godot" "$root/export_presets.cfg" "$stage/"
mkdir -p "$stage/assets"
cp "$root/assets/icon.png" "$root/assets/menu_landscape.webp" "$stage/assets/"
bundle_textures=true
# GitHub Actions artifacts can be downloaded by users with access to the repository.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  bundle_textures=false
else
  for texture in grass_top.png grass_side.tga dirt.png cobblestone.png log_oak.png leaves_oak_opaque.png water_still.png lava_still.png glass.png torch_on.png log_oak_top.png; do
    cp "$root/assets/$texture" "$stage/assets/"
  done
fi
python3 - "$stage/export_presets.cfg" "$team_id" "$bundle_id" "$bundle_textures" <<'PYTHON'
from pathlib import Path
import re
import sys

preset = Path(sys.argv[1])
content = preset.read_text()
content = content.replace('application/app_store_team_id=""', f'application/app_store_team_id="{sys.argv[2]}"\napplication/export_project_only=true')
content = content.replace('application/bundle_identifier="org.voxelfoundry.game"', f'application/bundle_identifier="{sys.argv[3]}"')
if sys.argv[4] == "false":
    content = re.sub(r', "res://assets/(?!(?:icon\.png|menu_landscape\.webp)")[^"]+"', "", content)
preset.write_text(content)
PYTHON
mkdir -p "$(dirname "$output")"
"${GODOT_BIN:-godot}" --headless --path "$stage" --export-debug iOS "$output"
test -f "${output%.ipa}.xcodeproj/project.pbxproj"
