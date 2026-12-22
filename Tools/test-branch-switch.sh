#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/manual
swiftc -parse-as-library -target arm64-apple-macos14.0 \
  -module-cache-path /private/tmp/gitang-clang-cache \
  Sources/Gitang/Git/*.swift Sources/Gitang/UI/FileSelection.swift Tests/BranchSwitchCheck.swift \
  -o .build/manual/branch-switch-check
.build/manual/branch-switch-check
