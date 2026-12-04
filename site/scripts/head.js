// 四个页面共用的 <head> 内联脚本，由 vite.config.js 的插件注入到 HTML 的 <!--shared-head--> 位置。
// 必须是内联、且排在样式表之前：首屏画出来之前就把主题定好，不闪白。
export const SHARED_HEAD = `<script>
(function () {
  var root = document.documentElement;
  var t = (/[?&]theme=(light|dark)/.exec(location.search) || [])[1] || null;
  if (!t) {
    try { t = localStorage.getItem("stic-theme"); } catch (e) { t = null; }
  }
  root.setAttribute("data-theme", t === "light" ? "light" : "dark");
  // 旧链接（#/about、#/docs/what）跳到现在的真实路径，?lang= 之类的参数原样带上
  var h = location.hash;
  if (h.indexOf("#/") === 0) {
    var q = h.indexOf("?");
    var seg = h.slice(2, q < 0 ? h.length : q).split("/").filter(Boolean);
    if (seg.length && ["about", "docs", "license"].indexOf(seg[0]) >= 0) {
      location.replace("%BASE_URL%" + seg.join("/") + "/" + (q < 0 ? "" : h.slice(q)));
    }
  }
})();
</script>`;
