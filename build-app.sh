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
build_slice() {
  arch=$1
  shift
  swiftc -parse-as-library -target "${arch}-apple-macos14.0" \
    "$@" -module-cache-path "$PWD/.build/ModuleCache" \
    Sources/Gitang/App/*.swift Sources/Gitang/Git/*.swift Sources/Gitang/UI/*.swift \
    -o "$output/Gitang-$arch"
}

binary="$app/Contents/MacOS/Gitang"
if [ "$app" = Gitang.app ]; then
    native_arch=$(uname -m)
    build_slice "$native_arch" "$@"
    cp "$output/Gitang-$native_arch" "$binary"
else
    build_slice arm64 "$@"
    build_slice x86_64 "$@"
    lipo -create "$output/Gitang-arm64" "$output/Gitang-x86_64" -output "$binary"
    for cpu in arm64 x86_64; do
        lipo "$binary" -verify_arch "$cpu"
    done
fi
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Gitang</string>
<key>CFBundleDisplayName</key><string>Gitang</string>
<key>CFBundleIdentifier</key><string>local.gitang.app</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>0.1.3</string>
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
    archive="Gitang-v$version-macos-universal.zip"
    mkdir -p dist
    ditto -c -k --norsrc --noextattr --keepParent "$app" "$output/$archive"
    mv "$output/$archive" "dist/$archive"
    cd dist
    shasum -a 256 "$archive" > "$archive.sha256"
    shasum -a 256 -c "$archive.sha256"
fi
