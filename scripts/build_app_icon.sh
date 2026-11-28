#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
source_image="${1:-$project_root/App/AppIconSource.jpg}"
output_icon="${2:-$project_root/App/AppIcon.icns}"
temporary_root="$(mktemp -d "${TMPDIR:-/tmp}/vbeep-icon.XXXXXX")"
master_png="$temporary_root/AppIcon-1024.png"

cleanup() {
    rm -rf -- "$temporary_root"
}
trap cleanup EXIT

export SWIFTPM_MODULECACHE_OVERRIDE="$project_root/.build/module-cache"
export CLANG_MODULE_CACHE_PATH="$project_root/.build/clang-module-cache"

swift "$project_root/scripts/generate_app_icon_master.swift" \
    "$source_image" \
    "$master_png"

swift "$project_root/scripts/pack_icns.swift" \
    "$master_png" \
    "$output_icon"

plutil -lint "$project_root/App/Info.plist" >/dev/null
print "Generated: $output_icon"
