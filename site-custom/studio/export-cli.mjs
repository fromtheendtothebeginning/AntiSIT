// 不开界面，直接把当前修改打包成成品目录。
// 用法：node studio/export-cli.mjs
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { spawn } from "node:child_process";
import { buildDeliver } from "./export.mjs";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, "..");
const STATE_FILE = path.join(HERE, "state.json");
const DIST = path.join(ROOT, "site", "dist");
const UPLOADS = path.join(HERE, "uploads");
const OUT = path.join(ROOT, "deliver", "antiSIT");

let state = { edits: [], tokens: [] };
try {
  state = JSON.parse(await fs.readFile(STATE_FILE, "utf8"));
} catch {
  console.log("还没有保存过修改，将生成一个原样站点。");
}

if (!state.edits?.length && !state.tokens?.length) {
  console.log("提示：当前没有任何修改，成品和线上原版完全一样。");
}

const result = await buildDeliver({ state, distDir: DIST, outDir: OUT, uploadsDir: UPLOADS });
const c = result.counts;

console.log("");
console.log("成品已生成：");
console.log("  " + result.outDir);
console.log(`  文字 ${c.text} · 样式 ${c.styles} · 设计令牌 ${c.tokens} · 图片 ${c.images} · 隐藏 ${c.hidden}`);
console.log("");
console.log("把该文件夹里的全部文件覆盖到：");
console.log("  /var/www/anticraft/dist/antiSIT/");
console.log("上传后按 Ctrl+F5 强制刷新。");
console.log("");

spawn("explorer.exe", [result.outDir], { detached: true, stdio: "ignore" }).unref();
