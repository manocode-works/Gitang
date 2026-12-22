#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p .build/manual
output=.build/manual
app=Gitang.app
case "${1:-}" in
  --homebrew) set -- -O -file-prefix-map "$PWD=." ;;
  --release)
    output=$(mktemp -d .build/release.XXXXXXXX)
    app="$output/Gitang.app"
    set -- -O -file-prefix-map "$PWD=."
    ;;
  "") set -- ;;
  *) echo "Usage: ./build-app.sh [--release|--homebrew]" >&2; exit 2 ;;
esac
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -parse-as-library -target arm64-apple-macos14.0 \
  "$@" -module-cache-path "$PWD/.build/ModuleCache" \
  Sources/Gitang/App/*.swift Sources/Gitang/Git/*.swift Sources/Gitang/UI/*.swift \
  -o "$output/Gitang"
cp "$output/Gitang" "$app/Contents/MacOS/Gitang"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Gitang</string>
<key>CFBundleDisplayName</key><string>Gitang</string>
<key>CFBundleIdentifier</key><string>local.gitang.app</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>0.1.2</string>
<key>CFBundleExecutable</key><string>Gitang</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Gitang.png</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
printf 'APPL????' > "$app/Contents/PkgInfo"
cp Assets/Gitang.png LICENSE "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
if [ "$app" != Gitang.app ]; then
    version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
    archive="Gitang-v$version-macos-arm64.zip"
    mkdir -p dist
    ditto -c -k --norsrc --noextattr --keepParent "$app" "$output/$archive"
    mv "$output/$archive" "dist/$archive"
    cd dist
    shasum -a 256 "$archive" > "$archive.sha256"
    shasum -a 256 -c "$archive.sha256"
fi
