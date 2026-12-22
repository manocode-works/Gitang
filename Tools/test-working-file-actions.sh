#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/manual
swiftc -target arm64-apple-macos14.0 -module-cache-path /private/tmp/gitang-clang-cache \
  Sources/Gitang/Git/*.swift Sources/Gitang/UI/FileSelection.swift Tests/WorkingFileActionsCheck.swift \
  -o .build/manual/working-file-actions-check
.build/manual/working-file-actions-check
