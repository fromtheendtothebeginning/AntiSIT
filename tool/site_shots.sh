#!/usr/bin/env bash
# 官网展示图 · 真机 / 模拟器截图工作流
#
#   tool/site_shots.sh            用当前唯一在线设备
#   DEVICE=emulator-5554 tool/site_shots.sh
#
# 流程：构建截图专用 debug APK（入口 tool/site_shots/harness.dart）
#   → 装到设备并启动 → 应用自己逐页渲染、按 3x 抓 PNG 写到应用外部目录
#   → 脚本拉回 build/site_shots/ → python tool/site_shots.py 导出 900 宽 JPEG。
#
# 为什么这么做：flutter test 里没有真实字体和 GPU 光栅化，抓出来文字是糊的；
# 只有跑在设备上截，才是用户真正看到的画面。
set -euo pipefail
cd "$(dirname "$0")/.."

PKG="top.anticraft.campus_service"
APK="build/app/outputs/flutter-apk/app-debug.apk"
OUT="build/site_shots"
REMOTE="/sdcard/Android/data/$PKG/files/site_shots"

if [ -n "${DEVICE:-}" ]; then
  ADB="adb -s $DEVICE"
elif [ "$(adb devices | awk '$2=="device"' | wc -l)" -ge 1 ]; then
  ADB="adb -s $(adb devices | awk '$2=="device"{print $1; exit}')"
else
  echo "✗ 没有在线的设备/模拟器。先启动一个：" >&2
  echo "    flutter emulators --launch Pixel_9" >&2
  exit 1
fi

echo "▸ 目标设备：$($ADB shell getprop ro.product.model | tr -d '\r') ($ADB)"
flutter build apk --debug -t tool/site_shots/harness.dart
$ADB install -r "$APK" >/dev/null
$ADB shell am force-stop "$PKG"
$ADB logcat -c
$ADB shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null

echo "▸ 等应用逐页截图（每张约 1.5s）…"
deadline=$((SECONDS + 300))
until $ADB logcat -d -s flutter:V 2>/dev/null | grep -q "SITE_SHOTS_DONE"; do
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "✗ 超时：没等到 SITE_SHOTS_DONE" >&2
    $ADB logcat -d -s flutter:V | tail -30 >&2
    exit 1
  fi
  sleep 2
done
$ADB logcat -d -s flutter:V | grep -o "SITE_SHOT [^ ]*" || true

rm -rf "$OUT"
$ADB pull "$REMOTE" "$OUT" >/dev/null
python tool/site_shots.py
