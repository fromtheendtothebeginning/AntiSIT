import React from "react";
import { createRoot } from "react-dom/client";
import App from "./App.jsx";
import "./styles/tokens.css";
import "./styles/base.css";
import "./styles/components.css";
import "./styles/pages.css";

// 不支持 View Transitions 的浏览器：页面自己淡入（见 base.css 的 .no-vt .page）
if (!("startViewTransition" in document)) document.documentElement.classList.add("no-vt");

createRoot(document.getElementById("root")).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
