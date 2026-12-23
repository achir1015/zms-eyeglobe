#!/bin/bash
# 測試小工具：t.sh <名稱> <參數…>  → 截圖 build/shots/<名稱>.png
G="/e/從零建置 Godot 賽車遊戲/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
O="E:/meta quest pro 眼動遊戲設計/build/shots"; mkdir -p "$O"
n=$1; shift
timeout ${T:-58} "$G" --path . ${RM:+--rendering-method $RM} --windowed --resolution 1280x720 -- --test ${NS---no-server} --no-xr --shot="$O/$n.png" "$@" 2>&1 | grep -vE "OpenXR|HMD|logged errors|Windows Mixed|SteamVR|^$|Godot Engine|Vulkan|OpenGL API|load_supported|leaked|at exit|were never freed|~[A-Z]|at: |_free_rids|Leaked|initialize_openxr|XR mode|normal mode" | head -${L:-30}
