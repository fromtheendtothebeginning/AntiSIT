#!/usr/bin/env bash
# 把待发布的 APK、校验文件、DSH 桥接插件上传到 anticraft.top 的暂存目录。
# 只写 staging/<version>/，不更新稳定版 latest.json / AntiSIT-latest.apk。
# 用法：bash tool/upload_release_staging.sh <版本> <apk> <plugin.tgz>
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

VERSION="${1:?用法: upload_release_staging.sh <版本> <apk> <plugin.tgz>}"
VERSION="${VERSION%%+*}"
APK="${2:?缺少 apk 路径}"
PLUGIN="${3:?缺少插件包路径}"
[ -f "$APK" ] || { echo "找不到 APK：$APK" >&2; exit 1; }
[ -f "$PLUGIN" ] || { echo "找不到插件包：$PLUGIN" >&2; exit 1; }

HOST="root@47.100.125.150"
DIR="/var/www/anticraft/dist/apk"
REMOTE_DIR="$DIR/staging/$VERSION"
SITE="https://anticraft.top/apk/staging/$VERSION"
STAGE="build/release-staging/$VERSION"
APK_NAME="AntiSIT-${VERSION}.apk"
PLUGIN_NAME=$(basename "$PLUGIN")

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp "$APK" "$STAGE/$APK_NAME"
cp "$PLUGIN" "$STAGE/$PLUGIN_NAME"
(
  cd "$STAGE"
  sha256sum "$APK_NAME" > "$APK_NAME.sha256"
  sha256sum "$PLUGIN_NAME" > "$PLUGIN_NAME.sha256"
)

ssh -o BatchMode=yes "$HOST" "mkdir -p '$REMOTE_DIR' && chmod 755 '$REMOTE_DIR'"
for f in "$APK_NAME" "$APK_NAME.sha256" "$PLUGIN_NAME" "$PLUGIN_NAME.sha256"; do
  scp -o BatchMode=yes "$STAGE/$f" "$HOST:$REMOTE_DIR/$f.uploading"
done
ssh -o BatchMode=yes "$HOST" \
  "cd '$REMOTE_DIR' && for f in '$APK_NAME' '$APK_NAME.sha256' '$PLUGIN_NAME' '$PLUGIN_NAME.sha256'; do mv \"\$f.uploading\" \"\$f\"; done"

check_hash() {
  local name="$1" want got
  want=$(awk '{print $1}' "$STAGE/$name.sha256" | tr -d '\r')
  got=$(ssh -o BatchMode=yes "$HOST" "sha256sum '$REMOTE_DIR/$name' | cut -d' ' -f1" | tr -d '\r')
  [ "$got" = "$want" ] || { echo "远端哈希不一致：$name（本机 $want / 远端 $got）" >&2; exit 1; }
  echo "哈希一致：$name $got"
}
check_hash "$APK_NAME"
check_hash "$PLUGIN_NAME"

echo "暂存就绪（稳定版 latest 未改动）："
echo "  $SITE/$APK_NAME"
echo "  $SITE/$APK_NAME.sha256"
echo "  $SITE/$PLUGIN_NAME"
echo "  $SITE/$PLUGIN_NAME.sha256"
