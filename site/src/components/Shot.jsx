import { shotSrc, shotSrcSet } from "../lib/shots.js";

const SIZES = "(max-width: 768px) 216px, 242px";

// 手机壳 + 截图。两套配色都渲染出来，用 CSS 按 <html data-theme> 只显示其中一张：
// 首屏前的内联脚本已经把主题定好，所以不会出现「浅色界面先闪一下深色截图」。
// 深色那张（默认主题）eager + fetchpriority=high —— 它是 LCP 图；浅色那张 lazy，隐藏时不下载。
export default function Shot({ id, alt, className = "phone", priority = false }) {
  return (
    <div className={className}>
      <div className="phone-screen">
        <img
          className="shot shot-dark"
          src={shotSrc(id, "dark")}
          srcSet={shotSrcSet(id, "dark")}
          sizes={SIZES}
          alt={alt}
          width="900"
          height="1947"
          loading={priority ? "eager" : "lazy"}
          fetchpriority={priority ? "high" : "auto"}
          decoding="async"
        />
        <img
          className="shot shot-light"
          src={shotSrc(id, "light")}
          srcSet={shotSrcSet(id, "light")}
          sizes={SIZES}
          alt={alt}
          width="900"
          height="1947"
          loading="lazy"
          decoding="async"
        />
      </div>
    </div>
  );
}
