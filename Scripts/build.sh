#!/bin/bash
# Assemble a standalone application from a clean source tree and pinned dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
here="$PWD"
build="$here/.build"
mkdir -p "$build"
plist=Resources/Info.plist
name=$(/usr/bin/plutil -extract CFBundleName raw "$plist")
exe=$(/usr/bin/plutil -extract CFBundleExecutable raw "$plist")
stage=$(mktemp -d "$build/assemble.XXXXXX")
trap 'rm -rf "$stage"' EXIT
out="$stage/$name.app/Contents"
mkdir -p "$out/MacOS" "$out/Helpers" "$out/Resources"

# Optional overrides allow offline builds with the matching release and Rust binary.
if [[ -z "${SCNOTES_ZIP:-}" ]]; then SCNOTES_ZIP="$build/SamsungCloudNotes-1.2.0-macOS.zip"; fi
if [[ ! -f "$SCNOTES_ZIP" ]]; then
  curl --fail --location --silent --show-error --retry 2 \
    "https://github.com/Clascheurduturfu/samsung-cloud-notes/releases/download/v1.2.0/SamsungCloudNotes-1.2.0-macOS.zip" \
    -o "$build/SamsungCloudNotes-1.2.0-macOS.zip.download"
  mv "$build/SamsungCloudNotes-1.2.0-macOS.zip.download" "$SCNOTES_ZIP"
fi
digest=$(shasum -a 256 "$SCNOTES_ZIP" | awk '{print $1}')
if [[ "$digest" != "12d445e9535e587f39dd99b21211f3911d08ceae1bd3fc2f769296b137f6e9f1" ]]; then
  echo "Samsung Cloud Notes archive checksum mismatch." >&2
  exit 1
fi
ditto -x -k "$SCNOTES_ZIP" "$stage/cloud"
cloud="$stage/cloud/Samsung Cloud Notes.app"
codesign --verify --strict --deep "$cloud"
ditto "$cloud" "$out/Helpers/Samsung Cloud Notes.app"

if [[ -z "${SDOCX_CLI:-}" ]]; then
  pin=c2acf1e5bdf4e9fc60b84130733538602c4c6e1e
  checkout="$build/sdocx-$pin"
  if [[ ! -e "$checkout" ]]; then
    git clone --depth 1 --branch sdocx-cli-v1.1.1 https://github.com/twangodev/sdocx.git "$checkout"
  fi
  [[ "$(git -C "$checkout" rev-parse HEAD)" = "$pin" ]]
  git -C "$checkout" diff --quiet HEAD --
  (cd "$checkout" && CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$HOME=/build" \
    cargo build --release --locked -p sdocx-cli)
  SDOCX_CLI="$checkout/target/release/sdocx-cli"
fi
lipo "$SDOCX_CLI" -verify_arch arm64
"$SDOCX_CLI" --version | grep -F '1.1.1'
install -m 755 "$SDOCX_CLI" "$out/Helpers/sdocx-cli"
codesign --force -s - "$out/Helpers/sdocx-cli"
cp Licenses/*.txt Licenses/NOTICES.md "$out/Resources/"
cp "$plist" "$out/Info.plist"
# The first TabNotes launcher used the macOS applet scroll icon.
# Generate the stock resources locally. Only the icon assets enter the reader.
template="$stage/IconTemplate.app"
/usr/bin/osacompile -o "$template" -e 'return'
icons="$template/Contents/Resources"
cp "$icons/applet.icns" "$out/Resources/"
if [[ -f "$icons/Assets.car" ]]; then
  cp "$icons/Assets.car" "$out/Resources/"
fi
bash Scripts/cloud.sh "$stage"
xcrun swiftc -parse-as-library -module-name SamsungNotesForMacUnofficial -swift-version 5 \
  -target arm64-apple-macosx14.0 -O -I "$stage" -L "$stage" -lNotesCloud Sources/*.swift -o "$out/MacOS/$exe"
chmod -R u+rwX,go+rX "$stage/$name.app"
codesign --force --sign - "$stage/$name.app"
codesign --verify --strict --deep "$stage/$name.app"
if [[ -d "$build/$name.app" ]]; then mv "$build/$name.app" "$stage/previous.app"; fi
mv "$stage/$name.app" "$build/$name.app"
printf 'Built %s\n' "$build/$name.app"
