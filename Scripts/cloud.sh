#!/bin/bash
# Build the account and read-only sync API against the pinned upstream sources.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?module output directory required}"
pin=ec2dd657cfa12abf8b6b07c941c450cdf2922aba
sourceRepo="${CLOUD_SOURCE:-$PWD/.build/samsung-cloud-notes-$pin}"
if [[ ! -d "$sourceRepo" ]]; then
  git clone --depth 1 --branch v1.2.0 https://github.com/Clascheurduturfu/samsung-cloud-notes.git "$sourceRepo"
fi
[[ "$(git -C "$sourceRepo" rev-parse "$pin^{commit}")" = "$pin" ]]
mkdir -p "$out"
scratch=$(mktemp -d "$out/source.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
git -C "$sourceRepo" archive "$pin" Sources/Shared/{Authentication,Cache,Cloud,Platform,RichText,NoteObjects,Drawing}.swift | tar -xf - -C "$scratch"
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 \
  -O -whole-module-optimization -module-name NotesCloud -emit-library -static -emit-module \
  -emit-module-path "$out/NotesCloud.swiftmodule" "$scratch"/Sources/Shared/*.swift \
  Cloud/*.swift -o "$out/libNotesCloud.a"
