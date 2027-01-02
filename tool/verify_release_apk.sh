#!/usr/bin/env bash
# 校验 release APK：versionName / versionCode 与 pubspec 一致，且签名有效。
# 用法：tool/verify_release_apk.sh <apk> [完整版本号，如 1.49.5-dev.9+334]
# 环境变量 RELEASE_CERT_SHA1（去冒号、小写）存在时强制比对发布证书指纹。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

APK="${1:?用法: tool/verify_release_apk.sh <apk> [完整版本号]}"
WANT_FULL="${2:-}"
if [ -z "$WANT_FULL" ]; then
  WANT_FULL=$(sed -n 's/^version: *\([0-9][0-9A-Za-z.+-]*\)[[:space:]]*$/\1/p' pubspec.yaml | head -1 | tr -d '\r')
fi
[ -f "$APK" ] || { echo "找不到 APK：$APK" >&2; exit 1; }
[ -n "$WANT_FULL" ] || { echo "读不到 pubspec.yaml 的 version" >&2; exit 1; }
case "$WANT_FULL" in
  *+*) ;;
  *) echo "版本号缺少 +构建号：$WANT_FULL" >&2; exit 1 ;;
esac
WANT_NAME="${WANT_FULL%%+*}"
WANT_CODE="${WANT_FULL##*+}"

find_sdk_tool() {
  local tool="$1" sdk cand
  for sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "${LOCALAPPDATA:-}/Android/Sdk" "$HOME/Android/Sdk"; do
    [ -n "$sdk" ] || continue
    cand=$(
      for f in "$sdk"/build-tools/*/"$tool" "$sdk"/build-tools/*/"$tool".exe \
        "$sdk"/build-tools/*/"$tool".bat "$sdk"/build-tools/*/"$tool".cmd; do
        [ -f "$f" ] && printf '%s\n' "$f"
      done | sort -V | tail -1
    )
    if [ -n "$cand" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  command -v "$tool" 2>/dev/null || true
}

AAPT=$(find_sdk_tool aapt)
APKSIGNER=$(find_sdk_tool apksigner)
[ -n "$AAPT" ] || { echo "找不到 aapt，请配置 Android SDK build-tools" >&2; exit 1; }
[ -n "$APKSIGNER" ] || { echo "找不到 apksigner，请配置 Android SDK build-tools" >&2; exit 1; }

BADGING=$("$AAPT" dump badging "$APK" 2>/dev/null | sed -n '1p')
APK_NAME=$(printf '%s\n' "$BADGING" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p" | tr -d '\r')
APK_CODE=$(printf '%s\n' "$BADGING" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p" | tr -d '\r')
if [ -z "$APK_NAME" ] || [ -z "$APK_CODE" ]; then
  echo "无法从 APK 读取 versionName / versionCode" >&2
  exit 1
fi
if [ "$APK_NAME" != "$WANT_NAME" ] || [ "$APK_CODE" != "$WANT_CODE" ]; then
  echo "APK 版本 $APK_NAME+$APK_CODE 与 pubspec 的 $WANT_NAME+$WANT_CODE 不一致" >&2
  exit 1
fi

CERT_OUT=$("$APKSIGNER" verify --print-certs "$APK" 2>&1) || {
  printf '%s\n' "$CERT_OUT" >&2
  echo "APK 签名校验失败" >&2
  exit 1
}
GOT=$(printf '%s\n' "$CERT_OUT" | sed -n 's/.*SHA-1 digest: //p' | head -1 | tr -d ':\r' | tr 'A-F' 'a-f')
[ -n "$GOT" ] || { echo "无法读取 APK 签名证书 SHA-1" >&2; exit 1; }

if [ -n "${RELEASE_CERT_SHA1:-}" ]; then
  WANT=$(printf '%s' "$RELEASE_CERT_SHA1" | tr -d ':\r ' | tr 'A-F' 'a-f')
  if [ "$GOT" != "$WANT" ]; then
    echo "APK 签名指纹 $GOT 与期望 $WANT 不符" >&2
    exit 1
  fi
  echo "APK 校验通过：$APK_NAME+$APK_CODE，签名指纹 $GOT"
else
  echo "APK 校验通过：$APK_NAME+$APK_CODE，签名有效（未设置 RELEASE_CERT_SHA1，未比对期望指纹）"
fi
