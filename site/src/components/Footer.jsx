import { NAV, SITE, asset, href } from "../lib/site.js";
import Icon from "./Icon.jsx";

export default function Footer() {
  return (
    <footer className="footer">
      <div className="footer-inner">
        <div className="footer-about">
          <div className="footer-brand">
            <img src={asset("img/sit-mark-96.png")} alt="" width="26" height="26" />
            <span>
              {SITE.name} · {SITE.cnName} — 校园服务客户端，源码以 {SITE.license.spdx} 开源
            </span>
          </div>
          <p className="footer-note">
            学生自己做的非官方项目 · 跟学校系统只做数据对接 · 这个页面不收集任何信息
          </p>
        </div>
        <div className="footer-nav">
          <div className="footer-links">
            {NAV.map((n) => (
              <a key={n.id} href={href(n.path)}>{n.label}</a>
            ))}
          </div>
          <div className="footer-links">
            <a href={SITE.repos.github.url} target="_blank" rel="noreferrer">GitHub <Icon name="external" size={12} /></a>
            <a href={SITE.repos.gitee.url} target="_blank" rel="noreferrer">Gitee <Icon name="external" size={12} /></a>
            <a href={SITE.mirror.latest} target="_blank" rel="noreferrer">版本信息</a>
          </div>
        </div>
      </div>
    </footer>
  );
}
