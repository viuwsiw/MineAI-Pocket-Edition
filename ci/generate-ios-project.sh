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
for texture in icon.png grass_top.png grass_side.tga dirt.png cobblestone.png log_oak.png leaves_oak_opaque.png water_still.png; do
  cp "$root/assets/$texture" "$stage/assets/"
done
python3 - "$stage/export_presets.cfg" "$team_id" "$bundle_id" <<'PY'
from pathlib import Path
import sys

preset = Path(sys.argv[1])
content = preset.read_text()
content = content.replace('application/app_store_team_id=""', f'application/app_store_team_id="{sys.argv[2]}"\napplication/export_project_only=true')
content = content.replace('application/bundle_identifier="org.voxelfoundry.game"', f'application/bundle_identifier="{sys.argv[3]}"')
preset.write_text(content)
PY
mkdir -p "$(dirname "$output")"
"${GODOT_BIN:-godot}" --headless --path "$stage" --export-debug iOS "$output"
test -f "${output%.ipa}.xcodeproj/project.pbxproj"
