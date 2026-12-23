#!/bin/bash
# 從 SSH 觸發：在 Mac 的「終端機」視窗執行 build-dmg.sh（公證需要已登入使用者的鑰匙圈）。結果在 ~/Developer/zms-eyeglobe-build/build.log，最後一行 EXIT=<代碼>。
mkdir -p ~/Developer/zms-eyeglobe-build
rm -f ~/Developer/zms-eyeglobe-build/build.log
osascript <<OSA
tell application "Terminal"
  do script "caffeinate -i bash ~/Developer/zms-eyeglobe/platform/macos/build-dmg.sh > ~/Developer/zms-eyeglobe-build/build.log 2>&1; echo EXIT=\$? >> ~/Developer/zms-eyeglobe-build/build.log; exit"
end tell
OSA
echo "已在終端機啟動 macOS 建置"
