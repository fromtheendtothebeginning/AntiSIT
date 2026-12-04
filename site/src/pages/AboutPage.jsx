import { PLUGIN_GROUPS, PRINCIPLES } from "../lib/data.js";
import { SITE, href } from "../lib/site.js";
import Icon from "../components/Icon.jsx";

const MILESTONES = [
  { when: "起因", title: "为什么做这个 App", desc: "学校教务系统、抢课、一卡通等服务分散，来回切换太麻烦，于是作者干脆自己做一个。" },
  { when: "做法", title: "每个功能各自独立", desc: "课表、校园码、成绩……各住各的包，互不牵扯。想删掉某个功能可随时删去" },
  { when: "分寸", title: "密码放在该放的地方", desc: "用户让服务器代连时，校园密码只填在服务器网站上；直连时，凭据只存在用户自己手机里，退出登录就自动清掉" },
  { when: "维护", title: "每天在用的东西，要天天维护", desc: "团队保障正常运行" }
];

export default function AboutPage() {
  return (
    <main className="main" id="main">
      <header className="page-hero">
        <p className="page-kicker">{SITE.tagline} · Flutter 3 / Material 3</p>
        <h1>介绍 · {SITE.name}</h1>
        <p className="lead">
          {SITE.name}（中文名 {SITE.cnName}）是给上海应用技术大学同学做的校园助手，
          手机上和电脑上都能下载使用。作者把各种功能整合为一个一站式 App
        </p>
      </header>

      <section className="section section-first">
        <div className="grid cols-2">
          <article className="panel">
            <h3>{SITE.name}是什么</h3>
            <div className="doc-prose">
              <p>
                一款手机 App，加上一套公开的取数接口。课表、校园码、成绩、学业情况、第二课堂、
                宿舍电费、考试安排、评教、拓展市场，都收在底栏几个页面里
              </p>
              <p>界面是玻璃质感：深色底子配上柔光，面板半透明</p>
            </div>
          </article>
          <article className="panel">
            <h3>{SITE.name}不是什么</h3>
            <div className="doc-prose">
              <p>
                不收集你的信息：App 里没有埋点，本地只存登录状态、课表和界面设置，
                退出登录账号密码状态自动消失
              </p>
            </div>
          </article>
        </div>
      </section>

      <section className="section">
        <div className="section-head">
          <h2>四条设计原则</h2>
        </div>
        <div className="grid cols-2">
          {PRINCIPLES.map((p) => (
            <article key={p.title} className="card">
              <h3>{p.title}</h3>
              <p>{p.desc}</p>
            </article>
          ))}
        </div>
      </section>

      <section className="section">
        <div className="section-head">
          <h2>一个主程序，三十多个包</h2>
        </div>
        <div className="grid cols-2">
          {PLUGIN_GROUPS.map((g) => (
            <article key={g.name} className="card">
              <h3>{g.name}</h3>
              <p>{g.note}</p>
              <ul className="pkg-list">
                {g.items.map((it) => <li key={it}>{it}</li>)}
              </ul>
            </article>
          ))}
        </div>
      </section>

      <section className="section">
        <div className="section-head">
          <h2>项目缘起</h2>
          <p className="section-sub">作者从「想查点东西」到「天天在改」，中间发生了什么。</p>
        </div>
        <ol className="steps">
          {MILESTONES.map((m, i) => (
            <li key={m.title} className="step">
              <div className="step-no">{String(i + 1).padStart(2, "0")}</div>
              <div className="step-body">
                <h4>{m.title} <span className="step-when">{m.when}</span></h4>
                <p>{m.desc}</p>
              </div>
            </li>
          ))}
        </ol>
      </section>

      <section className="cta-band">
        <div>
          <h3>技术栈</h3>
          <p>{SITE.tech.join(" · ")}。数据存在本机，联网走 JWT 令牌</p>
          <p>直连模式把连学校系统的那套流程整个搬进了 App，加解密都在本地做。</p>
        </div>
        <div className="cta-actions">
          <a className="btn" href={href("docs/")}>
            开发文档 <Icon name="arrow" size={15} />
          </a>
          <a className="btn ghost" href={href("license/")}>开源协议</a>
        </div>
      </section>
    </main>
  );
}
