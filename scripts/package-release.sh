#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--use-built-app" ) ]]; then
    echo "Usage: $0 [--use-built-app]" >&2
    exit 2
fi

commit=$(git rev-parse HEAD)
changes=$(git status --porcelain)
if [[ -n "$changes" ]]; then
    echo "Commit or set aside local changes before packaging a release." >&2
    exit 1
fi

# Relinking even the same source can change an ad-hoc code requirement.
# Allow packaging the exact copy whose permissions and behavior were tested.
if [[ "${1:-}" != "--use-built-app" ]]; then
    bash scripts/build-app.sh
fi
app="$PWD/dist/BarFold.app"
cmp Resources/Info.plist "$app/Contents/Info.plist"
codesign --verify --strict --deep -R='identifier "cn.aichanning.BarFold"' "$app"
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
arch=$(lipo -archs "$app/Contents/MacOS/BarFold")
dmg="BarFold-$version-$arch.dmg"
out="$PWD/dist/release"

work=$(mktemp -d "${TMPDIR:-/tmp}/BarFold.XXXXXX")
mount="$work/mount"
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach "$mount" || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT

mkdir "$work/image" "$work/files" "$mount"
git archive --format=zip --prefix=BarFold/ --output="$work/files/BarFold-source.zip" "$commit"
unzip -tq "$work/files/BarFold-source.zip"
cp docs/INSTALL.md "$work/files/"
cp docs/INSTALL.md "$work/image/"
ditto --norsrc "$app" "$work/image/BarFold.app"
ln -s /Applications "$work/image/Applications"

hdiutil create -volname "BarFold $version" -fs HFS+ -srcfolder "$work/image" -format UDZO "$work/files/$dmg"
hdiutil verify "$work/files/$dmg"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$work/files/$dmg"
mounted=true
codesign --verify --deep --strict "$mount/BarFold.app"
cmp "$app/Contents/MacOS/BarFold" "$mount/BarFold.app/Contents/MacOS/BarFold"
cmp Resources/Info.plist "$mount/BarFold.app/Contents/Info.plist"
cmp docs/INSTALL.md "$mount/INSTALL.md"
[[ "$(readlink "$mount/Applications")" == /Applications ]]
hdiutil detach "$mount"
mounted=false

mkdir -p "$out"
(
    cd "$work/files"
    shasum -a 256 "$dmg" BarFold-source.zip INSTALL.md > SHA256SUMS.txt
    mv "$dmg" BarFold-source.zip INSTALL.md SHA256SUMS.txt "$out/"
    cd "$out"
    shasum -a 256 -c SHA256SUMS.txt
)
printf 'BarFold %s (%s)\n%s\n' "$version" "$commit" "$out"
