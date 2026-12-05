import { useRef, useState } from "react";
import { FEATURES } from "../lib/data.js";
import { SITE } from "../lib/site.js";
import Icon from "../components/Icon.jsx";
import Phone from "../components/Phone.jsx";
import PluginMap from "../components/PluginMap.jsx";
import Reveal from "../components/Reveal.jsx";
import { useTilt } from "../lib/useReveal.js";

const DAILY = FEATURES.filter((f) => f.group === "daily");
const EXTRA = FEATURES.filter((f) => f.group === "extra");

// 首屏手机周围的四个标签：点一下，手机里的模拟应用就跳到对应页面
const DEMO_SHORTCUTS = [
  { page: "timetable", label: "课表", icon: "calendar", pos: "c1" },
  { page: "ecard", label: "校园码", icon: "qr", pos: "c2" },
  { page: "grades", label: "成绩", icon: "chart", pos: "c3" },
  { page: "electricity", label: "电费", icon: "bolt", pos: "c4" }
];

// 两种连接方式各配一条数据流示意：光点沿着虚线从手机流到学校系统
function Flow({ kind }) {
  return (
    <div className="flow" aria-hidden="true">
      <span className="flow-node"><Icon name="phone" size={15} />你的手机</span>
      <span className="flow-line" />
      {kind === "server" && (
        <>
          <span className="flow-node"><Icon name="server" size={15} />AntiSIT 服务器</span>
          <span className="flow-line second" />
        </>
      )}
      <span className="flow-node end"><Icon name="school" size={15} />学校系统</span>
    </div>
  );
}

export default function HomePage({ onNavigate, theme }) {
  const phoneRef = useRef(null);
  const [shortcut, setShortcut] = useState(null);
  useTilt(phoneRef, 14);
  const wide = DAILY[0];
  const rest = DAILY.slice(1);

  return (
    <main className="main" id="main" tabIndex={-1}>
      {/* ---------- 首屏 ---------- */}
      <section className="hero" data-tilt-zone>
        <div className="hero-copy">
          <p className="hero-eyebrow">
            <span className="live" aria-hidden="true" />
            上海应用技术大学 · 学生自己做的校园 App
          </p>
          <h1>
            校园里要查的，<br />
            <span className="lit">打开就有。</span>
          </h1>
          <p className="hero-lead">
            课表、校园码、成绩、第二课堂、宿舍电费，以前散在四五个系统里，现在都在这一个 App 里。
            手机里的演示可以直接操作；哪个功能不想用，去「插件管理」关掉就行。
          </p>
          <div className="hero-actions">
            <a className="btn primary" href={SITE.repos.gitee.releases} target="_blank" rel="noreferrer">
              <Icon name="download" size={16} /> 下载 APK
            </a>
            <button type="button" className="btn ghost" onClick={() => onNavigate("docs")}>
              <Icon name="book" size={16} /> 看开发文档
            </button>
          </div>
          <p className="hero-meta">
            <span>{SITE.apkMinAndroid}</span>
            <span>Windows 也能用</span>
            <span>{SITE.license.spdx} 开源</span>
            <span>没有广告</span>
          </p>
        </div>

        <div className="hero-visual">
          {DEMO_SHORTCUTS.map((s) => (
            <button
              key={s.page}
              type="button"
              className={"chip " + s.pos}
              onClick={() => setShortcut({ page: s.page })}
            >
              <Icon name={s.icon} size={14} />{s.label}
            </button>
          ))}
          <div ref={phoneRef} className="tilt">
            <Phone shortcut={shortcut} theme={theme} />
          </div>
        </div>
      </section>

      {/* ---------- 插件依赖树 ---------- */}
      <section className="section" id="plugin-map">
        <Reveal className="section-head">
          <h2>三十多个插件，谁依赖谁</h2>
          <p className="section-sub">
            和 App 里「插件管理」的依赖关系是同一份数据。点类别收起或展开，点插件看它依赖谁、被谁依赖；拖动平移，按钮缩放。
          </p>
        </Reveal>
        <Reveal delay={1}>
          <PluginMap />
        </Reveal>
      </section>

      {/* ---------- 功能 ---------- */}
      <section className="section">
        <Reveal className="section-head">
          <h2>每天要看的，和顺手用得上的</h2>
          <p className="section-sub">不想要哪个，去「插件管理」关掉就行。</p>
        </Reveal>

        <div className="feature-grid">
          <Reveal className="glow feature wide" delay={1}>
            <div className="feature-ico"><Icon name={wide.icon} size={24} /></div>
            <h3>{wide.title}</h3>
            <p>{wide.desc}</p>
          </Reveal>
          {rest.map((f, i) => (
            <Reveal key={f.title} className="glow feature" delay={(i % 3) + 1}>
              <div className="feature-ico"><Icon name={f.icon} size={20} /></div>
              <h3>{f.title}</h3>
              <p>{f.desc}</p>
            </Reveal>
          ))}
        </div>

        <Reveal className="section-label" delay={1}>顺手的小东西</Reveal>
        <div className="feature-list">
          {EXTRA.map((f, i) => (
            <Reveal
              key={f.title}
              className={"feature-row" + (i === EXTRA.length - 1 ? " span" : "")}
              delay={(i % 2) + 1}
            >
              <div className="mini"><Icon name={f.icon} size={16} /></div>
              <div>
                <h3>{f.title}</h3>
                <p>{f.desc}</p>
              </div>
            </Reveal>
          ))}
        </div>
      </section>

      {/* ---------- 两种接入方式 ---------- */}
      <section className="section">
        <Reveal className="section-head">
          <h2>数据从哪儿来，你定</h2>
          <p className="section-sub">
            两种走法，在「我的 → 连接设置」里随时换。自己搭的服务器也能用，只要接口对得上。
          </p>
        </Reveal>
        <div className="connect">
          <Reveal className="glow connect-card" delay={1}>
            <Flow kind="server" />
            <h3>服务器模式</h3>
            <p>
              填服务器地址和账号就能用。校园密码只填在服务器网站上，App 从头到尾不碰它。
              课表还能在手机和网站之间同步。
            </p>
            <span className="tag">推荐</span>
          </Reveal>
          <Reveal className="glow connect-card" delay={2}>
            <Flow kind="direct" />
            <h3>直连模式</h3>
            <p>
              App 自己拿着你的凭据去问学校系统，不经过任何第三方。适合在校园网里用，抢课也要用这个。
              退出登录时保存的密码会一起清掉。
            </p>
            <span className="tag">抢课要用这个</span>
          </Reveal>
        </div>
      </section>

      {/* ---------- 行动号召 ---------- */}
      <Reveal className="cta">
        <div>
          <h3>代码都在这儿，想改就改</h3>
          <p>整个项目以 GPL-3.0 开源，随便改、随便发。改完的版本也要同样开源。</p>
        </div>
        <div className="cta-actions">
          <a className="btn primary" href={SITE.repos.github.url} target="_blank" rel="noreferrer">
            <Icon name="github" size={16} /> 开源仓库
          </a>
          <button type="button" className="btn ghost" onClick={() => onNavigate("license")}>
            读一读协议 <Icon name="arrow" size={15} />
          </button>
        </div>
      </Reveal>
    </main>
  );
}
