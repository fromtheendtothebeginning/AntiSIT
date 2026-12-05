import { PLUGIN_GROUPS, PRINCIPLES } from "../lib/data.js";
import { SITE } from "../lib/site.js";
import Icon from "../components/Icon.jsx";
import Reveal from "../components/Reveal.jsx";

const MILESTONES = [
  {
    title: "为什么做这个",
    desc: "教务系统只有电脑版好用，二课活动要一页页翻，余额和电费又分在三个地方。查点东西得来回切，干脆自己做一个。"
  },
  {
    title: "每个功能各自独立",
    desc: "课表、校园码、成绩各住各的包，互不牵扯。哪个功能不想留，删掉那行依赖就行。"
  },
  {
    title: "密码放在该放的地方",
    desc: "让服务器代连时，校园密码只填在服务器网站上；直连时，凭据只存在你自己手机里，退出登录就清掉。"
  },
  {
    title: "每天在用的东西，得能天天修",
    desc: "发版走一条自动流水线，改完推上去，你下次点「检查更新」就能拿到。"
  }
];

export default function AboutPage({ onNavigate }) {
  return (
    <main className="main" id="main" tabIndex={-1}>
      <header className="page-hero">
        <p className="page-kicker">{SITE.tagline}</p>
        <h1>关于 {SITE.name}</h1>
        <p className="lead">
          上海应用技术大学的学生做的校园助手，手机和电脑上都能用。它不是学校官方的东西，只是把散在几个系统里的信息收在一起，让你少切几次。
        </p>
      </header>

      <section className="about-pair">
        <Reveal className="panel" delay={1}>
          <h3>它是什么</h3>
          <p>一个 App，加一套公开的取数接口。课表、校园码、成绩、学业情况、第二课堂、宿舍电费、考试安排、评教、拓展市场，都收在底栏几个页面里。</p>
          <p>界面是玻璃质感，深色打底。颜色只用两种：钢蓝管信息，香槟金管「这个要点你」。</p>
        </Reveal>
        <Reveal className="panel" delay={2}>
          <h3>它不是什么</h3>
          <p>不是学校做的官方应用，也不是把网页套个壳——每个页面都是原生画的，跟学校系统之间只做数据对接。</p>
          <p>不收集你的信息：没有埋点，本地只存登录状态、课表和界面设置，退出登录就清掉。</p>
        </Reveal>
      </section>

      <section className="section">
        <Reveal className="section-head">
          <h2>四条设计原则</h2>
          <p className="section-sub">代码怎么拆，都由这四条决定。</p>
        </Reveal>
        <div className="principles">
          {PRINCIPLES.map((p, i) => (
            <Reveal key={p.title} className="glow principle" delay={(i % 2) + 1}>
              <span className="no">{String(i + 1).padStart(2, "0")}</span>
              <div>
                <h3>{p.title}</h3>
                <p>{p.desc}</p>
              </div>
            </Reveal>
          ))}
        </div>
      </section>

      <section className="section">
        <Reveal className="section-head">
          <h2>一个主程序，三十多个包</h2>
          <p className="section-sub">
            37 个包放在同一个工作区里，一次 <span className="mono">flutter pub get</span> 全部装好。
          </p>
        </Reveal>
        <div className="pkg-grid">
          {PLUGIN_GROUPS.map((g, i) => (
            <Reveal key={g.name} className="glow pkg-card" delay={(i % 2) + 1}>
              <h3>{g.name}</h3>
              <p>{g.note}</p>
              <ul className="pkg-list">
                {g.items.map((it) => <li key={it}>{it}</li>)}
              </ul>
            </Reveal>
          ))}
        </div>
      </section>

      <section className="section">
        <Reveal className="section-head">
          <h2>它是怎么长成这样的</h2>
        </Reveal>
        <ol className="steps">
          {MILESTONES.map((m, i) => (
            <Reveal key={m.title} as="li" className="step" delay={(i % 2) + 1}>
              <span className="step-no">{String(i + 1).padStart(2, "0")}</span>
              <div className="step-body">
                <h4>{m.title}</h4>
                <p>{m.desc}</p>
              </div>
            </Reveal>
          ))}
        </ol>
      </section>

      <Reveal className="cta">
        <div>
          <h3>技术栈</h3>
          <p>{SITE.tech.join(" · ")}。数据存在本机，联网走 JWT 令牌。</p>
          <p>直连模式把连学校系统的那套流程整个搬进了 App，加解密都在本地做。</p>
        </div>
        <div className="cta-actions">
          <button type="button" className="btn primary" onClick={() => onNavigate("docs")}>
            开发文档 <Icon name="arrow" size={15} />
          </button>
          <button type="button" className="btn ghost" onClick={() => onNavigate("license")}>开源协议</button>
        </div>
      </Reveal>
    </main>
  );
}
