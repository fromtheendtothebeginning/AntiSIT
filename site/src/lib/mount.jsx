import { createRoot, hydrateRoot } from "react-dom/client";

// 预渲染过的页面（#root 里已有内容）走 hydrate：DOM 原地接管，图片不会重新解码闪烁；
// 开发模式（#root 是空的）直接客户端渲染。
export function mount(node) {
  const root = document.getElementById("root");
  if (root.firstElementChild) hydrateRoot(root, node);
  else createRoot(root, node);
}
