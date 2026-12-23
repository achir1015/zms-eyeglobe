#!/bin/bash
# 在 Mac 上匯出 macOS 版（Intel＋Apple 晶片通用）→ Developer ID 簽章＋公證 → DMG。
# 公證要用登入使用者的鑰匙圈：請用 platform/macos/in-terminal.sh 從 SSH 觸發（在 Mac 的「終端機」視窗執行）。
# 產出：~/Developer/zms-eyeglobe-build/ZMSEyeGlobe-macOS.dmg
set -e
PROJ=~/Developer/zms-eyeglobe
BUILD=~/Developer/zms-eyeglobe-build
OUT=$BUILD/macos
GODOT=~/Developer/godot/Godot.app/Contents/MacOS/Godot
NAME="資料助秘眼動查詢遊戲"
ENT="$PROJ/platform/macos/entitlements.plist"

rm -rf "$OUT" && mkdir -p "$OUT"
"$GODOT" --headless --path "$PROJ" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$PROJ" --export-release "macOS" "$OUT/ZMSEyeGlobe.app" > "$OUT/export.log" 2>&1 || true
grep -E "ERROR" "$OUT/export.log" | grep -v -i openxr | tail -5 || true
[ -d "$OUT/ZMSEyeGlobe.app" ] || { echo "匯出失敗"; exit 1; }
cd "$OUT"
mv ZMSEyeGlobe.app "$NAME.app"
xattr -cr "$NAME.app"

SIGN_KC="$HOME/Library/Keychains/zms-signing.keychain-db"
if [ -f "$SIGN_KC" ] && [ -f "$HOME/Developer/zms-signing/kc.pass" ]; then
  security unlock-keychain -p "$(cat "$HOME/Developer/zms-signing/kc.pass")" "$SIGN_KC"
fi
IDENT=$(security find-identity -v -p codesigning | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)
if [ -n "$IDENT" ]; then
  echo "== 簽章（$IDENT）"
  # 先簽內層 framework／dylib，再簽 App
  find "$NAME.app/Contents" \( -name "*.dylib" -o -name "*.so" \) -type f -print0 | xargs -0 -I{} codesign --force --timestamp --options runtime -s "$IDENT" "{}"
  find "$NAME.app/Contents" -name "*.framework" -type d -print0 | xargs -0 -I{} codesign --force --timestamp --options runtime -s "$IDENT" "{}"
  codesign --force --timestamp --options runtime --entitlements "$ENT" -s "$IDENT" "$NAME.app"
else
  echo "== 簽章（ad-hoc）"
  codesign --force --deep -s - "$NAME.app"
fi
codesign --verify --deep --strict "$NAME.app" && echo "簽章 OK"

NOTARY="${NOTARY_PROFILE:-zms-notary}"
notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY" --wait --timeout 90m | tee "$OUT/notary.txt"
  grep -q "status: Accepted" "$OUT/notary.txt" || {
    ID=$(grep -m1 "  id:" "$OUT/notary.txt" | awk '{print $2}')
    [ -n "$ID" ] && xcrun notarytool log "$ID" --keychain-profile "$NOTARY" || true
    echo "公證失敗"; exit 1; }
}
CAN=""
if [ -n "$IDENT" ] && [ -z "${SKIP_NOTARY:-}" ] && xcrun notarytool history --keychain-profile "$NOTARY" >/dev/null 2>&1; then CAN=1; fi
if [ -n "$CAN" ]; then
  echo "== 公證 App"
  ditto -c -k --keepParent "$NAME.app" app.zip
  notarize app.zip
  xcrun stapler staple "$NAME.app"
  rm -f app.zip
fi

echo "== DMG"
rm -rf dmg && mkdir dmg && ditto "$NAME.app" "dmg/$NAME.app" && ln -s /Applications dmg/應用程式
DMG="$BUILD/ZMSEyeGlobe-macOS.dmg"
rm -f "$DMG"
SIZE=$(( $(du -sm dmg | cut -f1) + 80 ))
for i in 1 2 3 4 5; do hdiutil create -volname "$NAME" -srcfolder dmg -ov -format UDZO -size ${SIZE}m "$DMG" >/dev/null && break; echo "hdiutil 重試 $i"; sleep 5; done
rm -rf dmg
if [ -n "$IDENT" ]; then codesign --force --timestamp -s "$IDENT" "$DMG"; fi
if [ -n "$CAN" ]; then
  echo "== 公證 DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl -a -vv -t install "$DMG" 2>&1 | head -2
  spctl -a -vv "$NAME.app" 2>&1 | head -2
fi
shasum -a 256 "$DMG"
du -h "$DMG"
echo "BUILD_DONE"
