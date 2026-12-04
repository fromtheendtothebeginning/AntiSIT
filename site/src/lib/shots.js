// 展示图：每页两套配色（dark / light），由 test/site_shots_test.dart 从当前源码生成，
// 再由 tool/site_shots.py 导出成 600 / 900 宽的 WebP。站点按访客主题二选一 —— 图永远跟着网站配色。
const WIDTHS = [600, 900];

export function shotSrc(id, theme, width = 900) {
  const suffix = theme === "light" ? "light" : "dark";
  return `${import.meta.env.BASE_URL}img/shots/${id}-${suffix}-${width}.webp`;
}

export function shotSrcSet(id, theme) {
  return WIDTHS.map((w) => `${shotSrc(id, theme, w)} ${w}w`).join(", ");
}
