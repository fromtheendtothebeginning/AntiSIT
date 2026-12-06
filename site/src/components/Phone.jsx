import { useEffect, useRef, useState } from "react";

const appUrl = import.meta.env.BASE_URL + "app-demo/index.html";
const logicalWidth = 390;

export default function Phone({ shortcut, theme }) {
  const screen = useRef(null);
  const frame = useRef(null);
  const [ready, setReady] = useState(false);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const element = screen.current;
    const resize = () => {
      const scale = element.clientWidth / logicalWidth;
      if (!scale) return;
      element.style.setProperty("--demo-scale", scale);
      element.style.setProperty("--demo-height", `${element.clientHeight / scale}px`);
    };
    const observer = new ResizeObserver(resize);
    observer.observe(element);
    resize();
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const timeout = setTimeout(() => setFailed(true), 20000);
    const receive = ({ source, origin, data }) => {
      if (source !== frame.current?.contentWindow || origin !== window.location.origin ||
          data?.type !== "antisit-demo:ready") return;
      clearTimeout(timeout);
      setReady(true);
      setFailed(false);
    };
    window.addEventListener("message", receive);
    return () => {
      clearTimeout(timeout);
      window.removeEventListener("message", receive);
    };
  }, [attempt]);

  useEffect(() => {
    if (!ready) return;
    frame.current.contentWindow.postMessage(
      { type: "antisit-demo:theme", theme },
      window.location.origin,
    );
  }, [ready, theme]);

  useEffect(() => {
    if (!ready || !shortcut) return;
    frame.current.contentWindow.postMessage(
      { type: "antisit-demo:navigate", page: shortcut.page },
      window.location.origin,
    );
  }, [ready, shortcut]);

  return (
    <div className="phone-wrap">
      <span className="phone-aura" aria-hidden="true" />
      <div className="phone">
        <div className="phone-screen" ref={screen}>
          <iframe
            ref={frame}
            key={attempt}
            className={ready ? "phone-demo" : "phone-demo loading"}
            src={appUrl}
            title="AntiSIT 客户端网页演示"
            sandbox="allow-scripts allow-same-origin allow-downloads"
            aria-hidden={!ready}
            tabIndex={ready ? undefined : -1}
            style={{ width: logicalWidth }}
          />
          {!ready && (
            <div className="phone-status">
              <p role="status">{failed ? "网页演示加载超时，请重试" : "正在加载客户端演示…"}</p>
              {failed && (
                <button type="button" className="btn ghost small" onClick={() => {
                  setFailed(false);
                  setAttempt(attempt + 1);
                }}>重新加载</button>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
