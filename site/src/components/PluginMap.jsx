import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Icon from "./Icon.jsx";
import { GRAPH_NODES, NODE_BY_ID, DEPENDENTS, GROUPS, KIND_LABEL } from "../lib/pluginData.js";
import "./PluginMap.css";

// 插件依赖树：以「AntiSIT 宿主」为根的思维导图。
// 宽屏：左边四类、右边四类，各自竖排成列；窄屏：全部收到右边，从上往下排。
// 点类别收起或展开，点插件高亮它的硬依赖（实线）与可选依赖（虚线），拖动平移，按钮缩放。
const SIDES = { left: ["core", "contract", "theme", "ai"], right: ["nav", "data", "notify", "ability"] };
const COL_GROUP = 150; // 类别离根多远
const COL_LEAF = 360; // 插件离根多远
const COL_GROUP_NARROW = 18;
const COL_LEAF_NARROW = 40;
const ROW_NARROW = 48;
const ROW = 30; // 每个插件一行
const GAP = 22; // 类别之间留白
const NARROW = "(max-width: 768px), (max-width: 1024px) and (pointer: coarse)";
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const ALL_GROUPS = [...SIDES.left, ...SIDES.right];
const defaultCollapsed = (narrow) =>
  Object.fromEntries(ALL_GROUPS.map((g) => [g, narrow]));

function computeLayout(collapsed, narrow) {
  const out = [];
  const sides = narrow ? { right: ALL_GROUPS } : SIDES;
  Object.keys(sides).forEach((side) => {
    const dir = side === "right" ? 1 : -1;
    const list = [];
    let y = 0;
    sides[side].forEach((g) => {
      const leaves = collapsed[g] ? [] : GRAPH_NODES.filter((n) => n.group === g);
      const rows = Math.max(leaves.length, 1);
      const start = y;
      const colGroup = narrow ? COL_GROUP_NARROW : COL_GROUP;
      const colLeaf = narrow ? COL_LEAF_NARROW : COL_LEAF;
      if (narrow) {
        // 窄屏：类别自己占一行，插件缩进排在它下面
        list.push({ key: "g:" + g, kind: "group", group: g, side, open: !collapsed[g], x: dir * colGroup, y: start });
        leaves.forEach((n, i) => list.push({ key: n.id, kind: "leaf", node: n, side, x: dir * colLeaf, y: start + (i + 1) * ROW_NARROW }));
        y += (leaves.length + 1) * ROW_NARROW + 8;
        return;
      }
      list.push({ key: "g:" + g, kind: "group", group: g, side, open: !collapsed[g], x: dir * colGroup, y: start + ((rows - 1) * ROW) / 2 });
      leaves.forEach((n, i) => list.push({ key: n.id, kind: "leaf", node: n, side, x: dir * colLeaf, y: start + i * ROW }));
      y += rows * ROW + GAP;
    });
    const top = narrow ? 96 : -(y - GAP) / 2;
    list.forEach((it) => out.push({ ...it, y: it.y + top }));
  });
  return out;
}

// 树上的连线：两头都横着出去，出来是一条 S 形
const hcurve = (a, b) => {
  const mx = ((a.x + b.x) / 2).toFixed(1);
  return "M" + a.x.toFixed(1) + " " + a.y.toFixed(1) + " C" + mx + " " + a.y.toFixed(1) + " " + mx + " " + b.y.toFixed(1) + " " + b.x.toFixed(1) + " " + b.y.toFixed(1);
};

// 选中后的依赖线：往中间鼓一点，同一列里的两条也不会叠在一起
const curve = (a, b, pull) => {
  const cx = ((a.x + b.x) / 2) * pull;
  const cy = ((a.y + b.y) / 2) * pull;
  return "M" + a.x.toFixed(1) + " " + a.y.toFixed(1) + " Q" + cx.toFixed(1) + " " + cy.toFixed(1) + " " + b.x.toFixed(1) + " " + b.y.toFixed(1);
};

export default function PluginMap() {
  const stageRef = useRef(null);
  const detailRef = useRef(null);
  const [narrow, setNarrow] = useState(() => window.matchMedia(NARROW).matches);
  const [collapsed, setCollapsed] = useState(() => defaultCollapsed(window.matchMedia(NARROW).matches));
  const [selected, setSelected] = useState(null);
  const [view, setView] = useState({ x: 0, y: 0, k: 1 });
  const [dragging, setDragging] = useState(false);
  const drag = useRef(null);
  const moved = useRef(false);
  const pointers = useRef(new Map());

  // 宽窄换挡：版式和默认展开状态跟着换
  useEffect(() => {
    const mq = window.matchMedia(NARROW);
    const onChange = () => {
      setNarrow(mq.matches);
      setCollapsed(defaultCollapsed(mq.matches));
      setSelected(null);
      pointers.current.clear();
      drag.current = null;
      moved.current = false;
      setDragging(false);
    };
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);

  const items = useMemo(() => computeLayout(collapsed, narrow), [collapsed, narrow]);
  const byKey = useMemo(() => new Map(items.map((it) => [it.key, it])), [items]);
  // 整棵树占的范围（相对根节点），用来「适应窗口」
  const ext = useMemo(() => {
    const box = { l: 76, r: 76, t: -100, b: 76 };
    items.forEach((it) => {
      const reach = it.kind === "leaf" ? 136 : 180;
      if (it.side === "right") box.r = Math.max(box.r, it.x + reach);
      else box.l = Math.max(box.l, -it.x + reach);
      box.t = Math.min(box.t, it.y - 26);
      box.b = Math.max(box.b, it.y + 26);
    });
    // 上面给缩放按钮留一行，下面留一点余量
    box.t -= 44;
    box.b += 16;
    return box;
  }, [items]);

  const fit = useCallback(() => {
    if (narrow) return;
    const el = stageRef.current;
    if (!el) return;
    const w = el.clientWidth;
    const h = el.clientHeight;
    const k = clamp(Math.min(w / (ext.l + ext.r), h / (ext.b - ext.t)), 0.3, 1.2);
    setView({
      x: (w - (ext.r - ext.l) * k) / 2,
      y: (h - (ext.b + ext.t) * k) / 2,
      k
    });
  }, [ext, narrow]);

  useEffect(() => { fit(); }, [fit]);
  useEffect(() => {
    const onResize = () => fit();
    window.addEventListener("resize", onResize);
    return () => window.removeEventListener("resize", onResize);
  }, [fit]);

  // 触控板双指缩放（浏览器会发成 ctrl + wheel）；普通滚轮照常滚页面
  useEffect(() => {
    if (narrow) return;
    const el = stageRef.current;
    if (!el) return;
    const onWheel = (e) => {
      if (!e.ctrlKey && !e.metaKey) return;
      e.preventDefault();
      const r = el.getBoundingClientRect();
      const px = e.clientX - r.left;
      const py = e.clientY - r.top;
      setView((v) => {
        const k = clamp(v.k * (e.deltaY < 0 ? 1.1 : 0.9), 0.3, 2.4);
        return { k, x: px - (px - v.x) * (k / v.k), y: py - (py - v.y) * (k / v.k) };
      });
    };
    el.addEventListener("wheel", onWheel, { passive: false });
    return () => el.removeEventListener("wheel", onWheel);
  }, [narrow]);

  // 拖动平移 / 双指缩放
  useEffect(() => {
    if (!dragging) return;
    const onMove = (e) => {
      const d = drag.current;
      if (!d) return;
      pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (pointers.current.size >= 2) {
        const [a, b] = [...pointers.current.values()];
        const dist = Math.hypot(a.x - b.x, a.y - b.y) || 1;
        const k = clamp(d.k * (dist / d.dist), 0.3, 2.4);
        const mx = (a.x + b.x) / 2 - d.rect.left;
        const my = (a.y + b.y) / 2 - d.rect.top;
        setView({ k, x: mx - (d.mx - d.x) * (k / d.k), y: my - (d.my - d.y) * (k / d.k) });
        moved.current = true;
        return;
      }
      if (e.pointerId !== d.id) return;
      const dx = e.clientX - d.cx;
      const dy = e.clientY - d.cy;
      if (!moved.current && Math.hypot(dx, dy) < 5) return;
      moved.current = true;
      setView((v) => ({ ...v, x: d.x + dx, y: d.y + dy }));
    };
    const onUp = (e) => {
      pointers.current.delete(e.pointerId);
      if (pointers.current.size === 0) {
        drag.current = null;
        setDragging(false);
      }
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
    window.addEventListener("pointercancel", onUp);
    return () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
      window.removeEventListener("pointercancel", onUp);
    };
  }, [dragging]);

  const onPointerDown = (e) => {
    if (e.pointerType === "mouse" && e.button !== 0) return;
    const rect = stageRef.current.getBoundingClientRect();
    pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const [a, b] = [...pointers.current.values()];
    drag.current = {
      id: e.pointerId,
      cx: e.clientX,
      cy: e.clientY,
      x: view.x,
      y: view.y,
      k: view.k,
      rect,
      dist: a && b ? Math.hypot(a.x - b.x, a.y - b.y) || 1 : 1,
      mx: a && b ? (a.x + b.x) / 2 - rect.left : 0,
      my: a && b ? (a.y + b.y) / 2 - rect.top : 0
    };
    moved.current = false;
    setDragging(true);
  };

  const zoom = (factor) => {
    const el = stageRef.current;
    if (!el) return;
    const cx = el.clientWidth / 2;
    const cy = el.clientHeight / 2;
    setView((v) => {
      const k = clamp(v.k * factor, 0.3, 2.4);
      return { k, x: cx - (cx - v.x) * (k / v.k), y: cy - (cy - v.y) * (k / v.k) };
    });
  };

  const toggleGroup = (g) => {
    setCollapsed((prev) => ({ ...prev, [g]: !prev[g] }));
    if (selected && NODE_BY_ID.get(selected).group === g) setSelected(null);
  };

  const pick = (id) => {
    setSelected((cur) => (cur === id ? null : id));
  };

  useEffect(() => {
    if (narrow && selected) detailRef.current?.scrollIntoView({ block: "nearest" });
  }, [narrow, selected]);

  const sel = selected ? NODE_BY_ID.get(selected) : null;
  const edges = useMemo(() => {
    if (!sel) return [];
    const me = byKey.get(sel.id);
    if (!me) return [];
    const list = [];
    sel.deps.forEach((d) => { const t = byKey.get(d); if (t) list.push({ from: me, to: t, kind: "hard" }); });
    sel.optional.forEach((d) => { const t = byKey.get(d); if (t) list.push({ from: me, to: t, kind: "soft" }); });
    const dep = DEPENDENTS.get(sel.id);
    if (dep) {
      dep.hard.forEach((d) => { const s = byKey.get(d); if (s) list.push({ from: s, to: me, kind: "hard" }); });
      dep.soft.forEach((d) => { const s = byKey.get(d); if (s) list.push({ from: s, to: me, kind: "soft" }); });
    }
    return list;
  }, [sel, byKey]);

  const linked = useMemo(() => {
    const set = new Set();
    if (sel) {
      set.add(sel.id);
      edges.forEach((e) => { set.add(e.from.key); set.add(e.to.key); });
    }
    return set;
  }, [sel, edges]);

  const jump = (id) => {
    const n = NODE_BY_ID.get(id);
    if (!n) return;
    setCollapsed((prev) => ({ ...prev, [n.group]: false }));
    setSelected(id);
  };

  const chip = (id) => {
    const n = NODE_BY_ID.get(id);
    if (!n) return null;
    return (
      <button key={id} type="button" className="pmap-chip" onClick={() => jump(id)}>
        {n.name}
      </button>
    );
  };

  const root = { x: 0, y: 0 };

  return (
    <div className="pmap">
      <div
        className={"pmap-stage" + (narrow ? " stacked" : "") + (dragging ? " dragging" : "")}
        ref={stageRef}
        style={narrow ? { height: 66 + ext.b } : undefined}
        onPointerDown={narrow ? undefined : onPointerDown}
        onClickCapture={(e) => {
          if (narrow || !moved.current || e.detail === 0) return;
          e.stopPropagation();
          e.preventDefault();
        }}
      >
        <div className="pmap-canvas" style={narrow ? undefined : { transform: "translate(" + view.x + "px," + view.y + "px) scale(" + view.k + ")" }}>
          <svg className="pmap-svg" viewBox="-1200 -900 2400 1800" aria-hidden="true">
            {items.map((it) => {
              if (it.kind !== "group") return null;
              return <path key={"r" + it.key} className="pmap-link main" d={hcurve(root, it)} />;
            })}
            {items.map((it) => {
              if (it.kind !== "leaf") return null;
              const g = byKey.get("g:" + it.node.group);
              return g ? <path key={"g" + it.key} className="pmap-link" d={hcurve(g, it)} /> : null;
            })}
            {edges.map((e, i) => (
              <path key={i} className={"pmap-edge " + e.kind} d={curve(e.from, e.to, 0.5)} markerEnd={"url(#pmap-arrow-" + e.kind + ")"} />
            ))}
            <defs>
              <marker id="pmap-arrow-hard" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
                <path d="M0 0 10 5 0 10z" className="pmap-arrow hard" />
              </marker>
              <marker id="pmap-arrow-soft" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
                <path d="M0 0 10 5 0 10z" className="pmap-arrow soft" />
              </marker>
            </defs>
          </svg>

          <div className="pmap-root">
            <img src="./img/sit-mark-512.png" alt="" width="40" height="40" />
            <b>AntiSIT</b>
            <i>宿主</i>
          </div>

          {items.map((it) =>
            it.kind === "group" ? (
              <button
                key={it.key}
                type="button"
                className={"pmap-node group " + it.side + (it.open ? " open" : "")}
                style={{ "--x": it.x, "--y": it.y }}
                aria-expanded={it.open}
                onClick={() => toggleGroup(it.group)}
              >
                <span className="pmap-dot" data-group={it.group} />
                {GROUPS[it.group].label}
                <em>{GRAPH_NODES.filter((n) => n.group === it.group).length}</em>
                <Icon name={it.open ? "chevron" : "plus"} size={12} />
              </button>
            ) : (
              <button
                key={it.key}
                type="button"
                className={"pmap-node leaf " + it.side + (selected === it.key ? " on" : "") + (sel && !linked.has(it.key) ? " dim" : "")}
                style={{ "--x": it.x, "--y": it.y }}
                aria-pressed={selected === it.key}
                onClick={() => pick(it.key)}
              >
                <span className="pmap-dot" data-kind={it.node.core ? "core" : it.node.contract ? "contract" : it.node.parts[0] ? it.node.parts[0][1] : "feature"} />
                {it.node.name}
              </button>
            )
          )}
        </div>

        {!narrow && <div className="pmap-tools">
          <button type="button" className="icon-btn" aria-label="放大视图" onClick={() => zoom(1.25)}><Icon name="plus" size={16} /></button>
          <button type="button" className="icon-btn" aria-label="缩小视图" onClick={() => zoom(0.8)}><Icon name="chevron" size={16} className="pmap-zoom-out" /></button>
          <button type="button" className="icon-btn" aria-label="适应画布" onClick={fit}><Icon name="grid" size={15} /></button>
        </div>}
      </div>

      <aside className="pmap-side">
        <div className="pmap-legend" aria-hidden="true">
          <span><i className="pmap-line hard" />硬依赖</span>
          <span><i className="pmap-line soft" />可选依赖</span>
          <span><i className="pmap-dot" data-kind="feature" />功能</span>
          <span><i className="pmap-dot" data-kind="theme" />主题</span>
          <span><i className="pmap-dot" data-kind="provider" />AI 提供商</span>
        </div>

        <div className="pmap-detail" ref={detailRef} aria-live="polite">
          {sel ? (
            <>
              <div className="pmap-detail-main">
                <span className="pmap-kind">{GROUPS[sel.group].label}</span>
                <h3>{sel.name}</h3>
                <p className="pmap-pkg">{sel.package}</p>
                {sel.parts.length > 0 && (
                  <ul className="pmap-parts">
                    {sel.parts.map(([id, kind]) => (
                      <li key={id}><code>{id}</code><span>{KIND_LABEL[kind]}</span></li>
                    ))}
                  </ul>
                )}
                <div className="pmap-deps">
                  <div>
                    <h4>硬依赖</h4>
                    <div className="pmap-chips">{sel.deps.length ? sel.deps.map(chip) : <em>无</em>}</div>
                  </div>
                  <div>
                    <h4>可选依赖</h4>
                    <div className="pmap-chips">{sel.optional.length ? sel.optional.map(chip) : <em>无</em>}</div>
                  </div>
                  <div>
                    <h4>被谁依赖</h4>
                    <div className="pmap-chips">
                      {(() => {
                        const dep = DEPENDENTS.get(sel.id);
                        const all = dep ? [...dep.hard, ...dep.soft] : [];
                        return all.length ? all.map(chip) : <em>无</em>;
                      })()}
                    </div>
                  </div>
                </div>
              </div>
              <div className="pmap-shot">
                <Icon name="widget" size={22} />
                <span>界面预览待补充</span>
              </div>
            </>
          ) : (
            <p className="pmap-empty">点击插件，查看它依赖哪些模块，以及哪些模块依赖它。{!narrow && "拖动可平移，按钮可缩放。"}</p>
          )}
        </div>
      </aside>
    </div>
  );
}
