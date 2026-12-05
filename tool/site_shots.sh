#!/usr/bin/env bash
# 官网展示图 · 真机 / 模拟器截图工作流
#
#   tool/site_shots.sh                  站内展示图（8 页 × 深/浅）
#   SET=extra tool/site_shots.sh        分镜补拍（插件管理 / 市场 / 外观 / AI / 电费 / 工坊…）
#   DEVICE=emulator-5554 tool/site_shots.sh
#
# 流程：构建截图专用 debug APK（入口 tool/site_shots/harness.dart）
#   → 装到设备并启动 → 应用自己逐页渲染、按 3x 抓 PNG 写到应用外部目录
#   → 脚本拉回 build/site_shots/。
#
# WebView 这类平台视图不在 Flutter 图层里：应用打印 SITE_SCREENCAP <name> 后等宿主，
# 宿主 adb screencap 抓整屏 → 写 ack 文件 → 应用继续。为此 extra 模式会把屏幕
# 临时设成 1170×2532 / 480dpi（= 390×844 dp @3x），并隐藏系统栏，截出来正好是画布尺寸。
#
# 为什么这么做：flutter test 里没有真实字体和 GPU 光栅化，抓出来文字是糊的。
set -euo pipefail
cd "$(dirname "$0")/.."

SET="${SET:-site}"
ONLY="${ONLY:-}"
# 工坊流式截图用的模型 Key（只在本机环境变量里，不写进仓库）
AI_KEY="${AI_KEY:-}"
AI_PROVIDER="${AI_PROVIDER:-deepseek}"
AI_MODEL="${AI_MODEL:-deepseek-flash}"
PKG="top.anticraft.campus_service"
APK="build/app/outputs/flutter-apk/app-debug.apk"
OUT="build/site_shots"
REMOTE="/sdcard/Android/data/$PKG/files/site_shots"
LOG="build/site_shots_logcat.txt"

if [ -n "${DEVICE:-}" ]; then
  ADB="adb -s $DEVICE"
elif [ "$(adb devices | awk '$2=="device"' | wc -l)" -ge 1 ]; then
  ADB="adb -s $(adb devices | awk '$2=="device"{print $1; exit}')"
else
  echo "✗ 没有在线的设备/模拟器。先启动一个：" >&2
  echo "    flutter emulators --launch Pixel_9" >&2
  exit 1
fi

echo "▸ 目标设备：$($ADB shell getprop ro.product.model | tr -d '\r') ($ADB)，集合：$SET"

restore_screen() {
  if [ "$SET" = "extra" ]; then
    $ADB shell wm size reset >/dev/null 2>&1 || true
    $ADB shell wm density reset >/dev/null 2>&1 || true
  fi
}
trap restore_screen EXIT

if [ "$SET" = "extra" ]; then
  # 平台视图只走 screencap：先把屏幕调成画布尺寸，截出来就是 1170×2532
  $ADB shell wm size 1170x2532 >/dev/null
  $ADB shell wm density 480 >/dev/null
  # 全屏模式第一次会弹「Viewing full screen」系统提示，会糊在截图正中：直接标记为已知
  $ADB shell settings put secure immersive_mode_confirmations confirmed >/dev/null 2>&1 || true
fi

flutter build apk --debug -t tool/site_shots/harness.dart --dart-define=SITE_SHOT_SET="$SET" --dart-define=SITE_SHOT_ONLY="$ONLY" \
  --dart-define=AI_KEY="$AI_KEY" --dart-define=AI_PROVIDER="$AI_PROVIDER" --dart-define=AI_MODEL="$AI_MODEL"
$ADB install -r "$APK" >/dev/null
$ADB shell am force-stop "$PKG"
mkdir -p "$OUT"
# 旧的 ack 文件会让应用误以为宿主已经抓过，先清掉
$ADB shell "rm -f $REMOTE/ack-*" >/dev/null 2>&1 || true
$ADB logcat -c
: >"$LOG"
( $ADB logcat -s flutter:V >"$LOG" 2>&1 & echo $! >/tmp/site_shots_logcat.pid ) 
$ADB shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null

echo "▸ 等应用逐页截图…（平台视图会请求宿主抓屏）"
deadline=$((SECONDS + 420))
declare -A handled
declare -A prepped
while :; do
  # ① 工坊流式：宿主代为输入 prompt 并发送，等模型开始出字后抓一帧
  while read -r name; do
    [ -z "$name" ] && continue
    [ "${prepped[$name]:-}" = "1" ] && continue
    prepped[$name]=1
    echo "  stream-prep → $name（输入 prompt 并发送）"
    # 坐标是画布 1170×2532 的物理像素：输入框 (300,2250)、发送键 (1048,2315)
    $ADB shell input tap 300 2250
    sleep 2
    $ADB shell input text "make%sa%spomodoro%stimer"
    sleep 1
    # 先收起输入法（否则截图上半个屏幕是键盘），再点发送
    $ADB shell input keyevent 4
    sleep 1
    $ADB shell input tap 1048 2315
    # 6 秒：工具调用之后，正文开始往外吐
    sleep 6
    $ADB shell screencap -p /sdcard/_site_shot.png
    $ADB pull /sdcard/_site_shot.png "$OUT/$name.png" >/dev/null
    handled[$name]=1
    $ADB shell "touch $REMOTE/ack-$name-prep; touch $REMOTE/ack-$name"
  done < <(grep -o "SITE_STREAM_PREP [a-zA-Z0-9_-]*" "$LOG" 2>/dev/null | awk '{print $2}' | sort -u)

  # ② 纯平台视图：直接抓屏
  while read -r name; do
    [ -z "$name" ] && continue
    [ "${handled[$name]:-}" = "1" ] && continue
    handled[$name]=1
    echo "  screencap → $name"
    $ADB shell screencap -p /sdcard/_site_shot.png
    $ADB pull /sdcard/_site_shot.png "$OUT/$name.png" >/dev/null
    $ADB shell "touch $REMOTE/ack-$name"
  done < <(grep -o "SITE_SCREENCAP [a-zA-Z0-9_-]*" "$LOG" 2>/dev/null | awk '{print $2}' | sort -u)

  if grep -q "SITE_SHOTS_DONE" "$LOG" 2>/dev/null; then
    break
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "✗ 超时：没等到 SITE_SHOTS_DONE" >&2
    grep -o "SITE_SHOT[^ ]* [a-zA-Z0-9_-]*" "$LOG" | tail -20 >&2
    break
  fi
  sleep 1
done

kill "$(cat /tmp/site_shots_logcat.pid)" 2>/dev/null || true
grep -o "SITE_SHOT [^ ]*" "$LOG" | sort -u || true

rm -rf /tmp/site_shots_pull
$ADB pull "$REMOTE" /tmp/site_shots_pull >/dev/null 2>&1 || true
if [ -d /tmp/site_shots_pull ]; then
  cp -f /tmp/site_shots_pull/*.png "$OUT"/ 2>/dev/null || true
fi

echo "▸ $OUT："
ls -1 "$OUT"/*.png | sed 's#.*/##'
