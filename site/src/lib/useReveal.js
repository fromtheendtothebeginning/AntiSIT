import { useEffect } from "react";

// 入场动画：给 .reveal 元素挂 IntersectionObserver，进入视口后打 .revealed。
// 新插入的节点（切页、切章节）由 MutationObserver 立刻补挂，不依赖父级重挂；
// 2.5 秒后仍未显示的节点直接显示 —— 宁可没有动画，也不能让内容空着。
const REVEALED = "revealed";
const finePointer = () =>
  typeof window !== "undefined" &&
  window.matchMedia("(hover: hover) and (pointer: fine)").matches &&
  !window.matchMedia("(prefers-reduced-motion: reduce)").matches;

export function useReveal() {
  useEffect(() => {
    const observed = new WeakSet();

    const io =
      "IntersectionObserver" in window
        ? new IntersectionObserver(
            (entries) => {
              entries.forEach((e) => {
                if (!e.isIntersecting) return;
                e.target.classList.add(REVEALED);
                io.unobserve(e.target);
              });
            },
            { rootMargin: "0px 0px -8% 0px", threshold: 0.05 }
          )
        : null;

    const pick = (node) => {
      if (node.nodeType !== 1) return;
      const els = [];
      if (node.classList && node.classList.contains("reveal")) els.push(node);
      if (node.querySelectorAll) els.push(...node.querySelectorAll(".reveal"));
      els.forEach((el) => {
        if (observed.has(el) || el.classList.contains(REVEALED)) return;
        observed.add(el);
        if (io) io.observe(el);
        else el.classList.add(REVEALED);
      });
    };

    pick(document.body);

    let mo = null;
    if (typeof MutationObserver !== "undefined") {
      mo = new MutationObserver((records) => {
        records.forEach((r) => r.addedNodes.forEach(pick));
      });
      mo.observe(document.body, { childList: true, subtree: true });
    }

    const sweep = setTimeout(() => {
      document.querySelectorAll(".reveal:not(.revealed)").forEach((el) => el.classList.add(REVEALED));
    }, 2500);

    return () => {
      clearTimeout(sweep);
      if (mo) mo.disconnect();
      if (io) io.disconnect();
    };
  }, []);
}

// 指针光晕：卡片（.glow / .card）记下指针位置写进 --mx / --my，底面与边框在指针附近亮起来；
// 同时把全局光斑 .spot 平移到指针处（带一点惯性）。只监听指针事件，不在滚动时做任何查询。
export function usePointerGlow() {
  useEffect(() => {
    if (!finePointer()) return;
    const spot = document.querySelector(".spot");
    let raf = 0;
    let running = false;
    let tx = window.innerWidth / 2;
    let ty = window.innerHeight * 0.3;
    let cx = tx;
    let cy = ty;

    const tick = () => {
      cx += (tx - cx) * 0.12;
      cy += (ty - cy) * 0.12;
      if (spot) spot.style.transform = `translate3d(${cx.toFixed(1)}px, ${cy.toFixed(1)}px, 0)`;
      if (Math.abs(tx - cx) > 0.4 || Math.abs(ty - cy) > 0.4) {
        raf = requestAnimationFrame(tick);
      } else {
        running = false;
        raf = 0;
      }
    };

    const onMove = (e) => {
      tx = e.clientX;
      ty = e.clientY;
      if (!running) {
        running = true;
        raf = requestAnimationFrame(tick);
      }
      const card = e.target && e.target.closest ? e.target.closest(".glow, .card") : null;
      if (card) {
        const r = card.getBoundingClientRect();
        card.style.setProperty("--mx", `${(e.clientX - r.left).toFixed(0)}px`);
        card.style.setProperty("--my", `${(e.clientY - r.top).toFixed(0)}px`);
      }
    };

    window.addEventListener("pointermove", onMove, { passive: true });
    return () => {
      window.removeEventListener("pointermove", onMove);
      cancelAnimationFrame(raf);
    };
  }, []);
}

// 3D 倾斜：指针在「手机周围那一圈」（四个功能标签围出来的圆）里时，手机朝指针方向转过去；
// 出了这个圆就回正。逐帧插值，标签也跟着反向偏移一点做视差。
export function useTilt(ref, strength = 14) {
  useEffect(() => {
    const el = ref.current;
    if (!el || !finePointer()) return;
    const zone = el.closest("[data-tilt-zone]") || el.parentElement || el;
    let rx = 0;
    let ry = 0;
    let tx = 0;
    let ty = 0;
    let raf = 0;
    // 入场动画（.tilt 上的 phone-in）先跑完：它让这一层按更大的倍率栅格化，之后倾斜时画面不发糊
    let ready = el.getAnimations ? el.getAnimations().length === 0 : true;
    const onAnimEnd = () => { ready = true; };
    el.addEventListener("animationend", onAnimEnd);

    const tick = () => {
      rx += (tx - rx) * 0.12;
      ry += (ty - ry) * 0.12;
      if (ready) {
        el.style.transform = `perspective(1200px) rotateX(${rx.toFixed(2)}deg) rotateY(${ry.toFixed(2)}deg)`;
        zone.style.setProperty("--px", (ry * -1.4).toFixed(1) + "px");
        zone.style.setProperty("--py", (rx * 1.4).toFixed(1) + "px");
      }
      if (!ready || Math.abs(tx - rx) > 0.02 || Math.abs(ty - ry) > 0.02) {
        raf = requestAnimationFrame(tick);
      } else {
        raf = 0;
      }
    };

    const kick = () => {
      if (!raf) raf = requestAnimationFrame(tick);
    };

    const onMove = (e) => {
      // 指针在手机屏幕上时不倾斜，方便点按
      if (e.target && e.target.closest && e.target.closest(".phone")) {
        if (tx !== 0 || ty !== 0) {
          tx = 0;
          ty = 0;
          kick();
        }
        return;
      }
      const r = el.getBoundingClientRect();
      const radius = Math.max(r.width, r.height) * 0.45;
      const outer = radius * 1.18;
      const dx = e.clientX - (r.left + r.width / 2);
      const dy = e.clientY - (r.top + r.height / 2);
      const d = Math.hypot(dx, dy);
      if (d > outer) {
        if (tx !== 0 || ty !== 0) {
          tx = 0;
          ty = 0;
          kick();
        }
        return;
      }
      // 圆的边缘一圈渐弱，进出不会突然跳
      const k = d > radius ? (outer - d) / (outer - radius) : 1;
      tx = -(dy / radius) * strength * k;
      ty = (dx / radius) * strength * k;
      kick();
    };

    window.addEventListener("pointermove", onMove, { passive: true });
    return () => {
      window.removeEventListener("pointermove", onMove);
      el.removeEventListener("animationend", onAnimEnd);
      cancelAnimationFrame(raf);
    };
  }, [ref, strength]);
}

// 主题：优先 localStorage（键名沿用 stic-theme，已存偏好不丢），其余默认深色
export function readTheme() {
  try {
    const saved = localStorage.getItem("stic-theme");
    if (saved === "light" || saved === "dark") return saved;
  } catch (e) {}
  return "dark";
}

// persist=false 时只改当前页面（挂载时同步 <html> 上的属性用），不写进用户偏好
export function applyTheme(theme, persist = true) {
  document.documentElement.setAttribute("data-theme", theme);
  if (!persist) return;
  try { localStorage.setItem("stic-theme", theme); } catch (e) {}
}
