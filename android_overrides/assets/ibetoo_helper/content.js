// ibetoo helper content script: reports <video>/<audio> sources the page exposes directly.
(function () {
  if (window.__ibetooHelper) return; window.__ibetooHelper = true;
  let port = null;
  try { port = browser.runtime.connectNative("ibetoo"); } catch (e) { return; }
  const sent = new Set();
  function scan() {
    try {
      document.querySelectorAll("video,audio,source").forEach((el) => {
        const u = el.currentSrc || el.src;
        if (u && /^https?:/i.test(u) && !sent.has(u)) {
          sent.add(u);
          port.postMessage({ type: "dommedia", url: u, page: location.href, top: window === window.top });
        }
      });
    } catch (e) {}
  }
  function str(v) { if (typeof v === "string") return v; try { return JSON.stringify(v); } catch (e) { return String(v); } }
  try {
    exportFunction(function (channel, data) { try { port.postMessage({ type: "jsmsg", channel: String(channel), data: str(data) }); } catch (e) {} },
      window.wrappedJSObject, { defineAs: "__ibPost" });
  } catch (e) {}
  port.onMessage.addListener(async (m) => {
    if (!m || m.op !== "eval") return;
    try {
      let r = window.wrappedJSObject.eval(String(m.js));
      if (r && typeof r.then === "function") r = await r;
      port.postMessage({ type: "evalReply", id: m.id, ok: true, data: r === undefined || r === null ? null : str(r) });
    } catch (e) { port.postMessage({ type: "evalReply", id: m.id, ok: false, data: String(e) }); }
  });
  port.postMessage({ type: "hello", page: location.href, top: window === window.top });
  document.addEventListener("DOMContentLoaded", scan);
  new MutationObserver(() => scan()).observe(document, { childList: true, subtree: true });
  setInterval(scan, 3000);
})();
