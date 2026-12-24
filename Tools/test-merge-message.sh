#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/manual
swiftc -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  -module-cache-path /private/tmp/gitang-clang-cache \
  Sources/Gitang/Git/*.swift Sources/Gitang/UI/FileSelection.swift Tests/MergeMessageCheck.swift \
  -o .build/manual/merge-message-check
.build/manual/merge-message-check
