#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/manual
swiftc -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  -module-cache-path /private/tmp/gitang-clang-cache \
  Sources/Gitang/Git/*.swift Sources/Gitang/UI/FileSelection.swift Tests/StatusRefreshCheck.swift \
  -o .build/manual/status-refresh-check
.build/manual/status-refresh-check
