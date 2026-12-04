// 站点级常量：所有外链 / 版本信息集中在这里，改一处全站生效。
export const SITE = {
  name: "AntiSIT",
  cnName: "应小站",
  fullName: "AntiSIT · 校园服务",
  tagline: "以匠心破常规",
  host: "anticraft.top",
  baseUrl: "https://anticraft.top",
  sitePath: "/antiSIT/",
  // 仓库双源：GitHub 为主开发仓，Gitee 为国内镜像（Release 附件国内直连快）
  repos: {
    github: {
      label: "GitHub",
      url: "https://github.com/fromtheendtothebeginning/AntiSIT",
      releases: "https://github.com/fromtheendtothebeginning/AntiSIT/releases",
      desc: "主仓库 · CI 构建发布 APK"
    },
    gitee: {
      label: "Gitee",
      url: "https://gitee.com/ender123/AntiSIT",
      releases: "https://gitee.com/ender123/AntiSIT/releases",
      desc: "国内镜像 · 下载更快"
    }
  },
  // 更新源：App 内检查更新的兜底镜像（latest.json 由发版脚本同步）
  mirror: {
    latest: "https://anticraft.top/apk/latest.json",
    apkBase: "https://anticraft.top/apk/"
  },
  license: {
    spdx: "GPL-3.0",
    name: "GNU General Public License v3.0",
    cn: "GNU 通用公共许可协议 第三版",
    url: "https://www.gnu.org/licenses/gpl-3.0.html",
    translations: "https://www.gnu.org/licenses/translations.html"
  },
  apkMinAndroid: "Android 7.0 以上",
  // 分类（首页/介绍页共用的功能事实）
  tech: ["Flutter 3 / Dart 3", "Material 3", "pub 工作区", "Cordis 拓展运行时"]
};

// path 都带结尾斜杠：页面是目录里的 index.html，nginx 直接按目录出
export const NAV = [
  { id: "home", label: "主页", path: "" },
  { id: "about", label: "介绍", path: "about/" },
  { id: "docs", label: "开发文档", path: "docs/" },
  { id: "license", label: "开源协议", path: "license/" }
];

const BASE = import.meta.env.BASE_URL; // "/antiSIT/"

// 站内链接：真实路径（可被搜索引擎抓取、可直接分享），不带 hash
export const href = (path = "") => BASE + path;

// public/ 下的静态资源（图标、截图）
export const asset = (path) => BASE + path;

// 绝对地址：canonical / og / sitemap 用
export const absoluteUrl = (path = "") => SITE.baseUrl + SITE.sitePath + path;

// 从 pathname 解析文档章节 id：/antiSIT/docs/what/ → what
export function docIdFromPath(pathname) {
  const rel = pathname.startsWith(BASE) ? pathname.slice(BASE.length) : pathname.replace(/^\/+/, "");
  const m = rel.match(/^docs\/([\w-]+)/);
  return m ? m[1] : "";
}
