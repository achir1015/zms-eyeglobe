#!/usr/bin/env bash
# 匯出 Meta Quest Pro 版 APK（OpenXR＋godot_openxr_vendors Meta 外掛、Gradle 建置）→ ../build/release/ZMSEyeGlobe-Quest.apk
# 金鑰在專案外 ../keystore/zmseyeglobe.jks（不進 git，請備份）
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(cd .. && pwd)"
GODOT="/e/從零建置 Godot 賽車遊戲/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64.exe"
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$ROOT/keystore/zmseyeglobe.jks"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=zmseyeglobe
# 密碼放在專案外的 ../keystore/password.txt（只在本機）
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(tr -d '\r\n' < "$ROOT/keystore/password.txt")"
mkdir -p "$ROOT/build/release"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
# 輸出寫到檔案（不要接管線：Gradle 背景程序會一直佔著管線，指令就永遠不結束）
rm -f "$ROOT/build/ZMSEyeGlobe-Quest.apk"
"$GODOT" --headless --path . --export-release "Quest" "$ROOT/build/ZMSEyeGlobe-Quest.apk" > "$ROOT/build/quest-export.log" 2>&1 || true
grep -E "ERROR|FAILED" "$ROOT/build/quest-export.log" | grep -v OpenXR | tail -20 || true
(cd android/build && ./gradlew --stop >/dev/null 2>&1) || true
cp "$ROOT/build/ZMSEyeGlobe-Quest.apk" "$ROOT/build/release/ZMSEyeGlobe-Quest.apk"
ls -la "$ROOT/build/release/ZMSEyeGlobe-Quest.apk"
