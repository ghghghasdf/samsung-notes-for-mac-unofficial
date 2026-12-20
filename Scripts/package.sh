#!/bin/bash
# Run after build.sh from a committed checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
git diff --quiet HEAD -- Cloud Sources Scripts Resources Licenses Tests README.md INSTALL.txt
name=$(plutil -extract CFBundleName raw Resources/Info.plist)
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
src="$PWD/.build/$name.app"
codesign --verify --strict --deep "$src"
cmp "$src/Contents/Info.plist" Resources/Info.plist
mkdir -p dist
stage=$(mktemp -d "$PWD/.build/image.XXXXXX")
trap 'rm -rf "$stage"' EXIT
image="$stage/image"
mkdir -p "$image/Source"
ditto --noextattr --noqtn "$src" "$image/$name.app"
ln -s /Applications "$image/Applications"
cp INSTALL.txt "$image/설치 안내.txt"
git archive --format=zip --prefix=reader/ -o "$image/Source/reader-source.zip" HEAD
pin=c2acf1e5bdf4e9fc60b84130733538602c4c6e1e
sdocx="${SDOCX_SOURCE:-$PWD/.build/sdocx-$pin}"
git -C "$sdocx" archive --format=zip --prefix=sdocx/ -o "$image/Source/sdocx-source.zip" "$pin"
cp Licenses/* "$image/Source/"
codesign --verify --deep --strict "$image/$name.app"
basename="Samsung-Notes-for-Mac-Unofficial-$version-arm64.dmg"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "$name" -srcfolder "$image" "$stage/$basename"
hdiutil verify -quiet "$stage/$basename"
mv "$stage/$basename" dist/
(cd dist && shasum -a 256 "$basename" > "$basename.sha256")
echo "dist/$basename"
