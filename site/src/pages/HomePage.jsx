import { useState } from "react";
import { FEATURES, SHOWCASE, STATS } from "../lib/data.js";
import { SITE, href } from "../lib/site.js";
import Icon from "../components/Icon.jsx";
import Shot from "../components/Shot.jsx";

export default function HomePage() {
  const [shot, setShot] = useState(SHOWCASE[0].id);
  const active = SHOWCASE.find((s) => s.id === shot) || SHOWCASE[0];

  return (
    <main className="main" id="main">
      {/* ---------- 首屏 ---------- */}
      <section className="hero">
        <div className="hero-copy">
          <p className="hero-kicker">
            上海应用技术大学 · 非官方校园助手 · {SITE.license.spdx} 开源
          </p>
          <h1>
            {SITE.name}{" "}
            <span className="hero-sub">你的一站式校园助手</span>
          </h1>
          <p className="hero-lead">
            {SITE.name}（{SITE.cnName}）是给上海应用技术大学本校学生做的一站式校园助手。
            以后使用课表、校园码、成绩、第二课堂、宿舍电费，大家不用再一个个找入口，打开 App 就全部可以实现。
            最重要的是它全程无广，只获取通知、精确闹钟、振动、开机广播、网络五个必要权限，不获取大家的位置和通讯录等隐私权限，使用过程安全性很高
          </p>
          <div className="hero-actions">
            <a className="btn" href={SITE.repos.gitee.releases} target="_blank" rel="noreferrer">
              <Icon name="download" size={16} /> 下载 APK
            </a>
            <a className="btn ghost" href={href("docs/")}>
              <Icon name="book" size={16} /> 看开发文档
            </a>
          </div>
          <dl className="hero-facts">
            {STATS.map((s) => (
              <div key={s.label}>
                <dt className="fact-value">{s.value}</dt>
                <dd className="fact-label">{s.label}</dd>
              </div>
            ))}
          </dl>
        </div>

        <div className="hero-visual">
          <Shot id="timetable" alt="AntiSIT 课程表界面" priority />
        </div>
      </section>

      {/* ---------- 效果呈现 ---------- */}
      <section className="section" aria-labelledby="showcase-title">
        <div className="section-head">
          <h2 id="showcase-title">效果呈现</h2>
          <p className="section-sub">
            下面是真实运行截图：配色与当前站点同步（深色 / 浅色各一套）
          </p>
        </div>

        <div className="showcase">
          <div className="showcase-stage">
            <Shot id={active.id} alt={active.title} className="showcase-phone" />
          </div>
          <div className="showcase-info">
            <div className="shot-tabs" role="group" aria-label="选择要看的界面">
              {SHOWCASE.map((s) => (
                <button
                  key={s.id}
                  type="button"
                  className={"shot-tab" + (s.id === shot ? " active" : "")}
                  aria-pressed={s.id === shot}
                  onClick={() => setShot(s.id)}
                >
                  {s.label}
                </button>
              ))}
            </div>
            <div className="shot-desc">
              <h3>{active.title}</h3>
              <p>{active.desc}</p>
            </div>
            <ul className="shot-bullets">
              {active.bullets.map((b) => <li key={b}>{b}</li>)}
            </ul>
          </div>
        </div>
      </section>

      {/* ---------- 功能 ---------- */}
      <section className="section" aria-labelledby="features-title">
        <div className="section-head">
          <h2 id="features-title">你要查的，基本都在这儿</h2>
          <p className="section-sub">
            除了课表、成绩等这些每天要看的之外，还有上课提醒、桌面小组件、拓展市场这些可自己DIY的小东西。
            不想要的直接去「插件管理」关掉就行
          </p>
        </div>
        <div className="feature-list">
          {FEATURES.map((f) => (
            <article key={f.title} className="card">
              <h3><Icon name={f.icon} size={18} />{f.title}</h3>
              <p>{f.desc}</p>
            </article>
          ))}
        </div>
      </section>

      {/* ---------- 两种接入方式 ---------- */}
      <section className="section" aria-labelledby="connect-title">
        <div className="section-head">
          <h2 id="connect-title">数据连接方式</h2>
          <p className="section-sub">
            两种方法，在「我的 → 连接设置」里随时换。只要接口形式对得上，自己搭的服务器也能用
          </p>
        </div>
        <div className="grid cols-2">
          <article className="card">
            <h3><Icon name="shield" size={18} />服务器模式</h3>
            <p>
              填服务器地址和账号就能用。校园密码只填在服务器网站上，由服务器去连校内网，App 从头到尾不碰密码。
              课表也能在手机和网站之间同步
            </p>
          </article>
          <article className="card">
            <h3><Icon name="code" size={18} />直连模式</h3>
            <p>
              让 App 自己拿着用户的凭据去问学校系统，不经任何第三方服务器。适合在校园网里用。用户退出登录时，保存的密码会一起清掉，保障隐私安全
            </p>
          </article>
        </div>
      </section>

      {/* ---------- 行动号召 ---------- */}
      <section className="cta-band">
        <div>
          <h3>想改点什么？代码都在这儿</h3>
          <p>整个项目以 GPL-3.0 开源，用户可以随便改、随便发给别人用。不过改完的版本也要同样开源</p>
        </div>
        <div className="cta-actions">
          <a className="btn" href={SITE.repos.github.url} target="_blank" rel="noreferrer">
            <Icon name="github" size={16} /> 开源仓库
          </a>
          <a className="btn ghost" href={href("license/")}>
            读一读协议 <Icon name="arrow" size={15} />
          </a>
        </div>
      </section>
    </main>
  );
}
