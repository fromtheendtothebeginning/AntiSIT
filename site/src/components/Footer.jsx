import { NAV, SITE } from "../lib/site.js";
import Icon from "./Icon.jsx";

export default function Footer({ onNavigate }) {
  return (
    <footer className="footer">
      <div className="footer-inner">
        <div className="footer-about">
          <div className="footer-brand">
            <img src="./img/sit-mark-512.png" alt="" width="26" height="26" />
            <span>
              {SITE.name} · {SITE.cnName} — 学生自制的非官方校园服务客户端，以 {SITE.license.spdx} 协议开源
            </span>
          </div>
          <p className="footer-note">本项目与学校官方无关，仅与校内系统进行数据对接；本官网为纯静态页面，不收集任何个人信息。</p>
        </div>
        <div className="footer-nav">
          <div className="footer-links">
            {NAV.map((n) => (
              <button key={n.id} type="button" onClick={() => onNavigate(n.id)}>{n.label}</button>
            ))}
          </div>
          <div className="footer-links">
            <a href={SITE.repos.github.url} target="_blank" rel="noreferrer">GitHub <Icon name="external" size={12} /></a>
            <a href={SITE.repos.gitee.url} target="_blank" rel="noreferrer">Gitee <Icon name="external" size={12} /></a>
          </div>
        </div>
      </div>
    </footer>
  );
}
