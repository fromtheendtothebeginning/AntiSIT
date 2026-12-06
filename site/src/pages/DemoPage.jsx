import { useRef, useState } from "react";
import Icon from "../components/Icon.jsx";
import Phone from "../components/Phone.jsx";
import { useTilt } from "../lib/useReveal.js";

const SHORTCUTS = [
  { page: "timetable", label: "课表", icon: "calendar", pos: "c1" },
  { page: "ecard", label: "校园码", icon: "qr", pos: "c2" },
  { page: "grades", label: "成绩", icon: "chart", pos: "c3" },
  { page: "electricity", label: "电费", icon: "bolt", pos: "c4" }
];

export default function DemoPage({ onNavigate, theme }) {
  const phoneRef = useRef(null);
  const [shortcut, setShortcut] = useState(null);
  useTilt(phoneRef, 14);

  return (
    <main className="main" id="main" tabIndex={-1}>
      <section className="hero demo-hero" data-tilt-zone>
        <div className="hero-copy">
          <h1>AntiSIT 网页演示</h1>
          <p className="hero-lead">点击手机体验 App。演示使用本地示例数据。</p>
          <div className="hero-actions">
            <button className="btn ghost" type="button" onClick={() => onNavigate("home")}>
              返回主页
            </button>
          </div>
        </div>
        <div className="hero-visual">
          <div className="demo-shortcuts" role="group" aria-label="演示快捷入口">
            {SHORTCUTS.map(({ page, label, icon, pos }) => (
              <button
                key={page}
                type="button"
                className={"chip " + pos}
                onClick={() => setShortcut({ page })}
              >
                <Icon name={icon} size={14} />{label}
              </button>
            ))}
          </div>
          <div ref={phoneRef} className="tilt">
            <Phone shortcut={shortcut} theme={theme} />
          </div>
        </div>
      </section>
    </main>
  );
}
