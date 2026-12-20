#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 \
  Sources/{Core,Ink,Pen,FolderTree}.swift Tests/ReaderChecks.swift -o .build/ReaderChecks
.build/ReaderChecks

xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 \
  Sources/UpdateTrust.swift Tests/UpdateChecks.swift -o .build/UpdateChecks
.build/UpdateChecks

cloud="$PWD/.build/AccountTests"
bash Scripts/cloud.sh "$cloud"
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 \
  -I "$cloud" -L "$cloud" -lNotesCloud Sources/{Core,Ink,Pen,FolderTree,Accounts,AccountSheet}.swift \
  Tests/AccountChecks.swift -o .build/AccountChecks
.build/AccountChecks
