import { FEATURES } from "../lib/data.js";
import { SITE } from "../lib/site.js";
import Icon from "../components/Icon.jsx";
import PluginMap from "../components/PluginMap.jsx";
import Reveal from "../components/Reveal.jsx";

const DAILY = FEATURES.filter((f) => f.group === "daily");
const EXTRA = FEATURES.filter((f) => f.group === "extra");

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

export default function HomePage({ onNavigate }) {
  const wide = DAILY[0];
  const rest = DAILY.slice(1);

  return (
    <main className="main" id="main" tabIndex={-1}>
      {/* ---------- 首屏 ---------- */}
      <section className="hero">
        <div className="hero-copy">
          <p className="hero-eyebrow">
            <span className="live" aria-hidden="true" />
            上海应用技术大学 · 学生自制的非官方校园客户端
          </p>
          <h1>
            校园常用服务，<br />
            <span className="lit">打开即查。</span>
          </h1>
          <p className="hero-lead">
            课程表、校园码、成绩与学业、第二课堂、宿舍电费——把分散在多个校内系统的日常查询，收进同一个原生客户端。
          </p>
          <div className="hero-actions">
            <a className="btn primary" href={SITE.repos.gitee.releases} target="_blank" rel="noreferrer">
              <Icon name="download" size={16} /> 下载 APK
            </a>
            <button type="button" className="btn ghost" onClick={() => onNavigate("docs")}>
              <Icon name="book" size={16} /> 阅读开发文档
            </button>
          </div>
          <p className="hero-meta">
            <span>{SITE.apkMinAndroid}</span>
            <span>支持 Windows 自构建</span>
            <span>{SITE.license.spdx} 开源</span>
            <span>无广告</span>
          </p>
        </div>

        <div className="hero-visual">
          <a className="hero-demo-link" href="#/demo">
            <img src="./img/sit-mark-512.png" alt="AntiSIT" width="512" height="512" />
            <span>打开网页演示 <Icon name="arrow" size={16} /></span>
          </a>
        </div>
      </section>

      {/* ---------- 插件依赖树 ---------- */}
      <section className="section" id="plugin-map">
        <Reveal className="section-head">
          <h2>三十余个插件，依赖关系清晰可见</h2>
          <p className="section-sub">
            与客户端「插件管理」使用同一份依赖数据。点击分类可展开或折叠，点击任意节点查看上下游依赖。
          </p>
        </Reveal>
        <Reveal delay={1}>
          <PluginMap />
        </Reveal>
      </section>

      {/* ---------- 功能 ---------- */}
      <section className="section">
        <Reveal className="section-head">
          <h2>高频刚需与实用增强</h2>
          <p className="section-sub">不需要的功能模块，随时可在「我的 → 插件管理」中停用。</p>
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

        <Reveal className="section-label" delay={1}>更多实用能力</Reveal>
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
          <h2>两种接入方式，按需自由切换</h2>
          <p className="section-sub">
            安装客户端后，可在「我的 → 连接设置」中随时切换，也支持接入你自己部署的兼容服务器。
          </p>
        </Reveal>
        <div className="connect">
          <Reveal className="glow connect-card" delay={1}>
            <Flow kind="server" />
            <h3>服务器模式</h3>
            <p>
              填写服务器地址与对应账号即可使用。校园账号密码仅在服务器网页端配置一次，客户端本地不保存校园密码；
              课表支持与网页端双向同步。
            </p>
            <span className="tag">推荐校外使用</span>
          </Reveal>
          <Reveal className="glow connect-card" delay={2}>
            <Flow kind="direct" />
            <h3>直连模式</h3>
            <p>
              客户端直接使用本地保存的校园凭据访问学校系统，不经过第三方服务器。适合校园网或校内 VPN 环境，抢课功能仅支持此模式；
              退出登录时会清除已保存的校园密码。
            </p>
            <span className="tag">抢课需用此模式</span>
          </Reveal>
        </div>
      </section>

      {/* ---------- 行动号召 ---------- */}
      <Reveal className="cta">
        <div>
          <h3>完整代码公开，欢迎参与改进</h3>
          <p>本项目采用 GPL-3.0 协议开源，欢迎查阅源码、反馈问题或提交改进；修改后对外分发须同样以 GPL-3.0 开源。</p>
        </div>
        <div className="cta-actions">
          <a className="btn primary" href={SITE.repos.github.url} target="_blank" rel="noreferrer">
            <Icon name="github" size={16} /> 查看仓库
          </a>
          <button type="button" className="btn ghost" onClick={() => onNavigate("license")}>
            阅读协议 <Icon name="arrow" size={15} />
          </button>
        </div>
      </Reveal>
    </main>
  );
}
