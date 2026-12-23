#!/usr/bin/env bash
# 匯出線上版 → site/play/（GitHub Pages）
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="/e/從零建置 Godot 賽車遊戲/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
mkdir -p site/play
"$GODOT" --headless --path . --export-release "Web" site/play/index.html > ../build/web-export.log 2>&1 || true
grep -E "ERROR" ../build/web-export.log | grep -v -i "openxr\|JSON" | head || true
rm -f site/play/*.import
ls -la site/play
