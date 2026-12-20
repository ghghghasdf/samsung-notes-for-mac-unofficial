#!/bin/bash
# Build, test and review the release first. The signing key stays on the publisher's Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
file="Samsung-Notes-for-Mac-Unofficial-$version-arm64.dmg"
notes="Releases/$version.md"
test "$(git branch --show-current)" = main
test -z "$(git status --porcelain)"
test "$(git remote get-url origin)" = https://github.com/ghghghasdf/samsung-notes-for-mac-unofficial.git
test -f "$notes"
(cd dist && shasum -a 256 -c "$file.sha256" && hdiutil verify -quiet "$file")
git fetch -q origin main downloads
git merge-base --is-ancestor origin/main HEAD
test "$(git rev-parse origin/downloads)" = "$(git rev-parse downloads)"
if git cat-file -e "downloads:$file" 2>/dev/null; then echo "Version exists"; exit 1; fi
if git show-ref --verify --quiet "refs/tags/v$version"; then echo "Tag exists";exit 1;fi
xcrun swift Scripts/SignUpdate.swift "$version" "dist/$file" "$notes" dist/update.json
test -x .build/UpdateChecks
.build/UpdateChecks dist/update.json "dist/$file" "$version"
before=$(git rev-parse origin/downloads)
tree=$(
  { git ls-tree "$before" | awk '$NF != "update.json"'
    for f in "$file" "$file.sha256" update.json; do
      blob=$(git hash-object -w "dist/$f")
      printf '100644 blob %s\t%s\n' "$blob" "$f"
    done
  } | git mktree
)
next=$(git commit-tree "$tree" -p "$before" -m "Signed macOS update $version")
if [[ "${1:-}" != "--publish" ]]; then
  echo "Signed and checked $version locally. Pass --publish to publish the version."
  exit 0
fi
git tag -a "v$version" -m "Samsung Notes for Mac Unofficial $version"
git push --atomic origin main "$next:refs/heads/downloads" "refs/tags/v$version"
git update-ref refs/heads/downloads "$next" "$before"
git fetch -q origin main downloads
test "$(git rev-parse origin/downloads)" = "$next"
