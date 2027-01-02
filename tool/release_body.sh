#!/usr/bin/env bash
# 生成 GitHub / Gitee 共用的 Release 正文。
# 用法：bash tool/release_body.sh <版本，不带 +构建号>
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

VERSION="${1:?用法: bash tool/release_body.sh <版本>}"
VERSION="${VERSION%%+*}"
PLUGIN_VERSION=$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' dsh_plugin/package.json | head -1 | tr -d '\r')
[ -n "$PLUGIN_VERSION" ] || { echo "读不到 dsh_plugin/package.json 的 version" >&2; exit 1; }
PLUGIN_NAME="dsh-antisit-bridge-${PLUGIN_VERSION}.tgz"
APK_NAME="AntiSIT-${VERSION}.apk"

echo "## AntiSIT ${VERSION}"
echo
case "$VERSION" in
  *-*)
    echo "**内测版**：会收到正在开发中的改动，可能不稳定；App 的「内测版」渠道只跟这种带预发布段的版本。"
    echo
    ;;
esac
echo "APK 直装（Android 7.0+）：下载 \`${APK_NAME}\` 安装，首次需允许「未知来源」。"
echo
echo "- 同一把发布密钥签名的版本可直接覆盖安装；覆盖安装会保留数据（登录态、课表）"
echo "- 从本机 \`flutter run\` / debug 构建换过来，或此前装的是其它签名的包，需先卸载"
echo "- 校验下载：\`sha256sum -c ${APK_NAME}.sha256\`"
echo
echo "### DSH Go 桥接插件"
echo
echo "- 附件 \`${PLUGIN_NAME}\`（校验 \`${PLUGIN_NAME}.sha256\`）随本 Release 一起发布；在 AntiSIT 的「MCP 连接」页面「DSH Go」卡片点「复制安装提示词」，即可让 DSH Go 本机引擎下载安装。"
echo "- 已安装旧版的用户请重新复制安装提示词升级插件并重启 DSH Go 本机引擎。"
echo
echo "### 本次更新"
PYTHONIOENCODING=utf-8 bash tool/release_notes.sh "$VERSION"
