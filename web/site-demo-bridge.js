const demoOrigin = window.location.origin;
const demoPages = new Set(["timetable", "ecard", "grades", "electricity"]);

window.bindAntiSitDemo = (navigate, setTheme) => {
  window.addEventListener("message", ({ source, origin, data }) => {
    if (source !== window.parent || origin !== demoOrigin) return;
    if (data?.type === "antisit-demo:navigate" && demoPages.has(data.page)) {
      navigate(data.page);
    }
    if (data?.type === "antisit-demo:theme" && ["dark", "light"].includes(data.theme)) {
      setTheme(data.theme);
    }
  });
  window.parent.postMessage({ type: "antisit-demo:ready" }, demoOrigin);
};
