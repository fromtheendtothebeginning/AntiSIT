import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// 只给预渲染用：把 src/entry-server.jsx 打成一个 Node 可直接 import 的模块（.ssr/，不进 dist）
export default defineConfig({
  base: "/antiSIT/",
  plugins: [react()],
  build: {
    outDir: ".ssr",
    ssr: "src/entry-server.jsx",
    emptyOutDir: true,
    rollupOptions: {
      output: { entryFileNames: "entry-server.js" }
    }
  }
});
