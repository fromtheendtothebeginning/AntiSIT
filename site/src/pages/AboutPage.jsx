import { PLUGIN_GROUPS, PRINCIPLES } from "../lib/data.js";
import { SITE } from "../lib/site.js";
import Icon from "../components/Icon.jsx";
import Reveal from "../components/Reveal.jsx";

const MILESTONES = [
  {
    title: "项目初衷",
    desc: "教务系统在手机端操作繁琐，第二课堂活动需要翻页筛选，校园卡余额与宿舍电费又分散在不同入口。我们希望用一个轻快的原生客户端把这些高频操作聚在一起。"
  },
  {
    title: "按功能独立分包",
    desc: "课程表、校园码、成绩单、宿舍电费各自封装在独立插件目录中，边界清晰。不需要某个模块时，移除对应依赖即可重新构建。"
  },
  {
    title: "凭据边界清晰",
    desc: "服务器模式下，校园密码仅存于服务器网页端；直连模式下，校园凭据仅保存在本机并直连学校系统，退出登录即清除密码并关闭自动重登。"
  },
  {
    title: "持续维护与更新",
    desc: "发版由自动化流水线完成签名与校验，应用内「我的 → 检查更新」支持稳定版与内测版切换，下载后自动校验完整性并清理安装包。"
  }
];

export default function AboutPage({ onNavigate }) {
  return (
    <main className="main" id="main" tabIndex={-1}>
      <header className="page-hero">
        <p className="page-kicker">{SITE.tagline}</p>
        <h1>关于 {SITE.name}</h1>
        <p className="lead">
          由上海应用技术大学学生自制的非官方校园服务客户端，提供 Android 安装包并支持自行构建 Windows 客户端。我们把分散在多个校内系统的日常服务整合到同一套原生界面中，减少反复切换与登录。
        </p>
      </header>

      <section className="about-pair">
        <Reveal className="panel" delay={1}>
          <h3>它是什么</h3>
          <p>一个开源客户端，配有一套文档化的开放接口规约。课程表、校园码、成绩单、学业情况、考试安排、第二课堂、宿舍电费、学生评教与拓展市场，都收拢在清晰的导航结构中。</p>
          <p>默认提供「液态玻璃」主题，并内置「墨白极简」与「青竹」配色方案，支持深浅色自动跟随系统，信息层级分明。</p>
        </Reveal>
        <Reveal className="panel" delay={2}>
          <h3>与学校系统的关系</h3>
          <p>校源通由学生独立开发。课程表、校园码等功能在客户端内呈现，数据来自对接的校内系统。</p>
          <p>客户端不含广告与商业统计埋点。登录态、本地课表及偏好设置均保存在本机；退出登录时会清除登录令牌与已保存的密码，并关闭自动重登。</p>
        </Reveal>
      </section>

      <section className="section">
        <Reveal className="section-head">
          <h2>四条架构原则</h2>
          <p className="section-sub">仓库的目录拆分与协作方式，都围绕这四条原则展开。</p>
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
          <h2>一个宿主，三十七个模块包</h2>
          <p className="section-sub">
            下方按用途列出 packages/ 目录里的契约层和全部插件。在仓库根目录运行 <span className="mono">flutter pub get</span> 即可解析依赖。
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
          <h2>我们如何打造并维护它</h2>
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
          <h3>技术栈与对接方式</h3>
          <p>{SITE.tech.join(" · ")}。本地配置与缓存保存在本机，服务器模式采用 JWT 鉴权。</p>
          <p>直连模式在客户端本地完成与学校系统的协议对接与加解密，不依赖中转服务器。</p>
        </div>
        <div className="cta-actions">
          <button type="button" className="btn primary" onClick={() => onNavigate("docs")}>
            阅读开发文档 <Icon name="arrow" size={15} />
          </button>
          <button type="button" className="btn ghost" onClick={() => onNavigate("license")}>查看开源协议</button>
        </div>
      </Reveal>
    </main>
  );
}
