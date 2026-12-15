#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

APP="${1:-dist/白小纯桌宠.app}"
ARCH="${PET_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64|x86_64) ;;
  *) echo "不支持的架构：$ARCH" >&2; exit 1 ;;
esac

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -target "$ARCH-apple-macosx13.0" -framework AppKit -framework WebKit \
  PetApp.swift -o "$APP/Contents/MacOS/baixiaochun-pet"

# 在临时目录应用 macOS 专用补丁，避免重复维护整份网页源码。
STAGE="$(mktemp -d)"
trap 'rm -R "$STAGE"' EXIT
ditto ../app/web "$STAGE/web"
patch -s -p1 -d "$STAGE" < web.patch
ditto "$STAGE/web" "$APP/Contents/Resources/web"
ditto ../app/skins "$APP/Contents/Resources/skins"
ditto overrides/skins "$APP/Contents/Resources/skins"
cp icon.png "$APP/Contents/Resources/icon.png"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.baixiaochun.pet.mac</string>
  <key>CFBundleName</key><string>白小纯桌宠</string>
  <key>CFBundleDisplayName</key><string>白小纯桌宠</string>
  <key>CFBundleExecutable</key><string>baixiaochun-pet</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>6</string>
  <key>CFBundleShortVersionString</key><string>1.5</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

SIGN_ID="${PET_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk -F '"' '/Apple Development/ { print $2; exit }')}"
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID="-"
  echo '未找到 Apple Development 证书：使用临时签名。更新后可能需要重新授予输入监控权限。' >&2
fi
codesign --force --deep --sign "$SIGN_ID" "$APP" >/dev/null
echo "$APP"
