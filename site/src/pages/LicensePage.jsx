import { useEffect, useMemo, useState } from "react";
import { SITE } from "../lib/site.js";
import Icon from "../components/Icon.jsx";
import GlassTabs from "../components/GlassTabs.jsx";
import Reveal from "../components/Reveal.jsx";
import enText from "../content/license-gpl3-en.txt?raw";
import zhText from "../content/license-gpl3-zh.txt?raw";

// 中文译本的分节标题（原文一、二、……十七、与〇、定义）——高亮成小标题，长文才有结构感
const ZH_SECTION = /^[〇一二三四五六七八九十]+、/;
const ZH_HEADER = /^【.*】$/;

function renderZh(text) {
  let lines = text.split("\n");
  // 源文件开头重复了一次标题（网页 h1 + 正文 h2），这里只留一份
  const titleIdx = lines.findIndex((l) => l.trim() === "GNU通用公共许可协议");
  if (titleIdx >= 0) {
    const second = lines.findIndex((l, i) => i > titleIdx && l.trim() === "GNU通用公共许可协议");
    if (second >= 0) lines = [...lines.slice(0, second), ...lines.slice(second + 1)];
  }
  return lines.map((line, i) => {
    const t = line.trim();
    if (!t) return null;
    if (ZH_HEADER.test(t)) return <div key={i} className="lp-h" style={{ color: "var(--gold)" }}>{t}</div>;
    if (ZH_SECTION.test(t) && t.length <= 22) return <div key={i} className="lp-h">{t}</div>;
    return <p key={i} className="lp-para">{t}</p>;
  });
}

function renderEn(text) {
  // 英文原文按 GPLv3 的段落规范排版：保持 \n 换行，仅把全大写小节标题加粗提亮
  const chunks = text.split(/\n{2,}/);
  return chunks.map((chunk, i) => {
    const t = chunk.trim();
    if (!t) return null;
    const isHeader = /^[\d\s]*[A-Z][A-Z \-,.]{4,}$/.test(t.split("\n")[0] || "");
    return <div key={i} className={"lp-para" + (isHeader ? " lp-h" : "")}>{t}</div>;
  });
}

export default function LicensePage() {
  // 允许 ?lang=en 直接打开英文原文（分享链接 / 截图用）
  const initial = () => {
    const src = (window.location.hash || "") + "&" + (window.location.search || "");
    const m = src.match(/lang=(zh|en)/);
    return m ? m[1] : "zh";
  };
  const [lang, setLang] = useState(initial);

  const rendered = useMemo(() => {
    return lang === "zh" ? renderZh(zhText) : renderEn(enText);
  }, [lang]);

  return (
    <main className="main" id="main" tabIndex={-1}>
      <header className="page-hero">
        <p className="page-kicker">{SITE.license.spdx} · 允许商用 · 允许修改 · 允许再分发</p>
        <h1>开源协议</h1>
        <p className="lead">
          {SITE.name} 采用 GNU 通用公共许可证第 3 版（GPL-3.0）。你可以自由使用、修改和分发软件。分发修改版时，须遵循同一许可证并按其要求提供对应源码。
        </p>
        <p className="lead lead-gap">
          下方提供双代码仓库入口，以及协议的中文参考译本与英文原文。中文译本仅供阅读参考，具有法律效力的文本以英文原文为准。
        </p>
      </header>

      <section className="license-layout">
        <Reveal className="license-toolbar">
          <div className="license-meta">
            <span>{SITE.license.cn}</span>
            <span>SPDX: {SITE.license.spdx}</span>
            <a href={SITE.license.url} target="_blank" rel="noreferrer">
              官方原文 <Icon name="external" size={12} />
            </a>
          </div>
          <GlassTabs
            items={[
              { id: "zh", label: "中文译本" },
              { id: "en", label: "英文原文" }
            ]}
            value={lang}
            onChange={setLang}
          />
        </Reveal>

        <Reveal delay={1}>
          <div className="license-side">
            {[
              { key: "github", icon: "github", repo: SITE.repos.github },
              { key: "gitee", icon: "gitee", repo: SITE.repos.gitee }
            ].map(({ key, icon, repo }) => (
              <a key={key} className="repo-card" href={repo.url} target="_blank" rel="noreferrer">
                <div className="repo-card-main">
                  <div className="repo-icon"><Icon name={icon} size={19} /></div>
                  <div className="repo-text">
                    <div className="repo-name">AntiSIT on {repo.label}</div>
                    <div className="repo-desc">{repo.desc}</div>
                  </div>
                </div>
                <span className="repo-go">前往仓库 <Icon name="external" size={12} /></span>
              </a>
            ))}
          </div>
        </Reveal>

        <Reveal delay={2}>
          <div className={"license-paper" + (lang === "en" ? " is-mono" : "")}>
            {lang === "zh" && (
              <div className="lp-sub">
                译者：阮坤良 &lt;peterrk@pku.edu.cn&gt;。本译本为非官方中文参考，仅用于辅助理解，
                法律效力以英文原文为准。来源：<a href={SITE.license.translations} target="_blank" rel="noreferrer">gnu.org/licenses/translations</a>。
              </div>
            )}
            {lang === "en" && (
              <div className="lp-sub">
                以下为仓库 LICENSE 文件中的协议原文，亦是唯一具有法律效力的版本。
                官方出处：<a href={SITE.license.url} target="_blank" rel="noreferrer">www.gnu.org/licenses/gpl-3.0</a>。
              </div>
            )}
            {rendered}
          </div>
        </Reveal>

        <Reveal className="grid cols-2" delay={3}>
          <div className="panel">
            <h3>你可以</h3>
            <ul className="shot-bullets">
              <li>自由使用与商用：个人使用、团队内部部署或商业用途均无需额外授权</li>
              <li>自由学习与修改：可任意查阅源码、定制功能或进行二次开发</li>
              <li>自由再分发：可分发原版或修改后的版本，但接收方必须享有同等自由</li>
              <li>个人私下修改：仅在个人设备运行且不对外分发时，不受公开源码条款约束</li>
            </ul>
          </div>
          <div className="panel">
            <h3>需遵守的义务</h3>
            <ul className="shot-bullets">
              <li>保持相同协议开源：对外分发修改版或衍生作品时，须同样以 GPL-3.0 授权并提供完整源码</li>
              <li>不得附加限制：不能通过额外条款或技术手段削弱协议赋予用户的权利</li>
              <li>保留版权与免责声明：须保留原作者版权声明、修改说明及「不提供任何担保」条款</li>
              <li>专利许可的范围与分发义务见 GPL-3.0 第 11 条</li>
            </ul>
          </div>
        </Reveal>

        <Reveal className="cta" delay={4}>
          <div>
            <h3>获取安装包或参与贡献</h3>
            <p>Releases 页面提供已签名的 Android 安装包。欢迎提交 Issue 或 Pull Request，在对应插件包内即可独立开发。</p>
          </div>
          <div className="cta-actions">
            <a className="btn primary" href={SITE.repos.gitee.releases} target="_blank" rel="noreferrer">
              <Icon name="download" size={16} /> 下载 APK
            </a>
            <a className="btn ghost" href={SITE.repos.github.url} target="_blank" rel="noreferrer">
              <Icon name="github" size={16} /> 访问 GitHub
            </a>
          </div>
        </Reveal>
      </section>
    </main>
  );
}
