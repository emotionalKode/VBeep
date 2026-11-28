#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
configuration="${1:-release}"

cd "$project_root"
export SWIFTPM_MODULECACHE_OVERRIDE="$project_root/.build/module-cache"
export CLANG_MODULE_CACHE_PATH="$project_root/.build/clang-module-cache"

if [[ ! -f "$project_root/App/AppIcon.icns" \
    || "$project_root/App/AppIconSource.jpg" -nt "$project_root/App/AppIcon.icns" ]]; then
    "$project_root/scripts/build_app_icon.sh"
fi

build_options=()
if swift build --help 2>/dev/null | grep -q -- "-debug-info-format"; then
    build_options+=("-debug-info-format" "none")
fi

swift build \
    --product VBeep \
    -c "$configuration" \
    --disable-sandbox \
    "${build_options[@]}"
binary_directory="$(
    swift build \
        --product VBeep \
        -c "$configuration" \
        --disable-sandbox \
        "${build_options[@]}" \
        --show-bin-path
)"

app_path="$project_root/dist/VBeep.app"
contents_path="$app_path/Contents"

if [[ -d "$app_path" ]]; then
    rm -rf -- "$app_path"
fi

mkdir -p "$contents_path/MacOS" "$contents_path/Resources"
cp "$binary_directory/VBeep" "$contents_path/MacOS/VBeep"
cp "$project_root/App/Info.plist" "$contents_path/Info.plist"
cp "$project_root/App/AppIcon.icns" "$contents_path/Resources/AppIcon.icns"
chmod +x "$contents_path/MacOS/VBeep"

plutil -lint "$contents_path/Info.plist" >/dev/null
codesign --force --deep --sign - "$app_path"

print "Built: $app_path"
