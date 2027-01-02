#!/usr/bin/env bash
# 本机构建并发布一个版本：检查 → 构建 → 校验 → 暂存 → 推 tag → Gitee。
# 用法：tool/release.sh <beta|stable> [--dry-run] [--skip-gitee]
# 前置：工作区干净（允许 .plan-mode/）、pubspec 已升版本、更新日志已写、
#       dart_defines.json 与 android/key.properties 已配置。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

CHANNEL_ARG="${1:-}"
case "$CHANNEL_ARG" in
  beta|stable) ;;
  *) echo "用法: tool/release.sh <beta|stable> [--dry-run] [--skip-gitee]" >&2; exit 2 ;;
esac
shift
DRY_RUN=0
SKIP_GITEE=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --skip-gitee) SKIP_GITEE=1 ;;
    *) echo "未知参数：$arg" >&2; exit 2 ;;
  esac
done

fail() { echo "发布中止：$*" >&2; exit 1; }

VERSION_FULL=$(sed -n 's/^version: *\([0-9][0-9A-Za-z.+-]*\)[[:space:]]*$/\1/p' pubspec.yaml | head -1 | tr -d '\r')
[ -n "$VERSION_FULL" ] || fail "读不到 pubspec.yaml 的 version"
case "$VERSION_FULL" in
  *+*) ;;
  *) fail "version 缺少 +构建号：$VERSION_FULL" ;;
esac
VERSION="${VERSION_FULL%%+*}"
BUILD="${VERSION_FULL##*+}"
case "$VERSION" in
  *-*) ACTUAL_CHANNEL=beta ;;
  *) ACTUAL_CHANNEL=stable ;;
esac
[ "$ACTUAL_CHANNEL" = "$CHANNEL_ARG" ] || fail "当前版本 $VERSION_FULL 属于 $ACTUAL_CHANNEL，不是 $CHANNEL_ARG"
if [ "$CHANNEL_ARG" = beta ]; then TAG="dev-$VERSION"; else TAG="v$VERSION"; fi

[ "$(git branch --show-current)" = "main" ] || fail "请在 main 分支发布"
DIRTY=$(git status --porcelain | grep -vE '^\?\? \.plan-mode/' || true)
[ -z "$DIRTY" ] || { printf '%s\n' "$DIRTY" >&2; fail "工作区有未提交改动"; }
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  fail "tag $TAG 已存在"
fi

for f in dart_defines.json android/key.properties dsh_plugin/package.json; do
  [ -f "$f" ] || fail "缺少 $f"
done
for cmd in flutter dart npm sha256sum scp ssh; do
  command -v "$cmd" >/dev/null 2>&1 || fail "找不到命令 $cmd"
done

PLUGIN_VERSION=$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' dsh_plugin/package.json | head -1 | tr -d '\r')
[ -n "$PLUGIN_VERSION" ] || fail "读不到 dsh_plugin/package.json 的 version"
PLUGIN_NAME="dsh-antisit-bridge-${PLUGIN_VERSION}.tgz"
APK="build/app/outputs/flutter-apk/app-release.apk"

echo "准备发布：$VERSION_FULL（$CHANNEL_ARG，tag $TAG）"
if [ "$DRY_RUN" = 1 ]; then
  echo "[dry-run] 将运行："
  echo "  dart run tool/check_version.dart --exclude-tag=$TAG"
  echo "  dart run tool/release_preflight.dart"
  echo "  flutter analyze --fatal-infos"
  echo "  flutter test"
  echo "  flutter build apk --release --dart-define-from-file=dart_defines.json"
  echo "  bash tool/verify_release_apk.sh $APK $VERSION_FULL"
  echo "  (cd dsh_plugin && npm pack --ignore-scripts --silent)"
  echo "  bash tool/upload_release_staging.sh $VERSION $APK dsh_plugin/$PLUGIN_NAME"
  echo "  git tag $TAG && git push origin main && git push origin $TAG"
  if [ "$SKIP_GITEE" = 0 ]; then echo "  bash tool/release_gitee.sh"; fi
  echo "[dry-run] 检查通过，未执行任何构建、上传或推送"
  exit 0
fi

dart run tool/check_version.dart --exclude-tag="$TAG"
dart run tool/release_preflight.dart
flutter analyze --fatal-infos
flutter test
flutter build apk --release --dart-define-from-file=dart_defines.json
bash tool/verify_release_apk.sh "$APK" "$VERSION_FULL"

(cd dsh_plugin && npm pack --ignore-scripts --silent >/dev/null)
PLUGIN_PATH="dsh_plugin/$PLUGIN_NAME"
[ -f "$PLUGIN_PATH" ] || fail "插件打包失败：没有生成 $PLUGIN_PATH"

bash tool/upload_release_staging.sh "$VERSION" "$APK" "$PLUGIN_PATH"

git tag "$TAG"
git push origin main
git push origin "$TAG"

if [ "$SKIP_GITEE" = 0 ]; then
  if ! bash tool/release_gitee.sh; then
    echo "警告：Gitee 发布失败；GitHub tag 已推送，可修复后单独重跑 tool/release_gitee.sh" >&2
  fi
fi

echo
echo "已推送 tag：$TAG"
echo "GitHub Actions：https://github.com/fromtheendtothebeginning/AntiSIT/actions/workflows/release.yml"
if [ "$CHANNEL_ARG" = stable ]; then
  echo "稳定版发布可见后同步镜像：bash tool/upload_mirror.sh $VERSION build/app/outputs/flutter-apk/app-release.apk"
fi
