// ibetoo helper background. Talks to the app through native messaging ("ibetoo").
const NATIVE = "ibetoo";
let port = null;
function connect() {
  try {
    port = browser.runtime.connectNative(NATIVE);
    port.onMessage.addListener(onNative);
    port.onDisconnect.addListener(() => { port = null; setTimeout(connect, 1500); });
    send({ type: "ready" });
  } catch (e) { port = null; setTimeout(connect, 1500); }
}
const registered = new Map(); // script id -> registered content script handle
const seen = new Map(); // tabId -> Set(url)
const MEDIA = /\.(m3u8|mpd|mp4|webm|mkv|m4a|mp3|aac|ogg|flac|ts)(\?|#|$)/i;
const MEDIA_TYPES = /^(video\/|audio\/|application\/(vnd\.apple\.mpegurl|x-mpegurl|dash\+xml))/i;
function send(m) { try { if (port) port.postMessage(m); } catch (e) {} }

browser.webRequest.onHeadersReceived.addListener((d) => {
  try {
    if (d.tabId < 0) return;
    let ct = "", len = 0;
    for (const h of d.responseHeaders || []) {
      const n = h.name.toLowerCase();
      if (n === "content-type") ct = h.value || "";
      else if (n === "content-length") len = parseInt(h.value || "0", 10) || 0;
    }
    if (!(MEDIA_TYPES.test(ct) || MEDIA.test(d.url))) return;
    if (/^(video|audio)\//i.test(ct) && len > 0 && len < 20000) return;
    let s = seen.get(d.tabId); if (!s) seen.set(d.tabId, s = new Set());
    if (s.has(d.url)) return; s.add(d.url); if (s.size > 200) s.clear();
    send({ type: "media", url: d.url, tabUrl: d.documentUrl || d.originUrl || "", mime: ct, size: len, pageTabId: d.tabId });
  } catch (e) {}
}, { urls: ["<all_urls>"] }, ["responseHeaders"]);
browser.tabs.onRemoved.addListener((id) => seen.delete(id));
browser.webNavigation.onBeforeNavigate.addListener((d) => { if (d.frameId === 0) seen.delete(d.tabId); });

function cookieOut(c) { return { name: c.name, value: c.value, domain: c.domain, path: c.path, secure: !!c.secure, httpOnly: !!c.httpOnly }; }

async function onNative(m) {
  if (!m || m.id === undefined) return;
  const reply = (ok, data, err) => send({ type: "reply", id: m.id, ok, data, error: err });
  try {
    switch (m.op) {
      case "getCookies": {
        const list = await browser.cookies.getAll({ url: m.url });
        return reply(true, list.map(cookieOut));
      }
      case "getAllCookies": {
        const host = (m.host || "").replace(/^\./, "");
        const list = await browser.cookies.getAll({ domain: host });
        return reply(true, list.map(cookieOut));
      }
      case "setCookies": {
        for (const c of m.cookies || []) {
          const o = { url: m.url, name: c.name, value: c.value, path: c.path || "/", secure: !!c.secure, httpOnly: !!c.httpOnly };
          if (c.domain) o.domain = c.domain;
          try { await browser.cookies.set(o); } catch (e) {}
        }
        return reply(true, true);
      }
      case "clearCookies": {
        const all = await browser.cookies.getAll({});
        await Promise.all(all.map((c) => browser.cookies.remove({
          url: (c.secure ? "https://" : "http://") + c.domain.replace(/^\./, "") + c.path, name: c.name, storeId: c.storeId }).catch(() => {})));
        return reply(true, all.length);
      }
      case "registerScripts": {
        for (const sc of m.scripts || []) {
          try { const old = registered.get(sc.id); if (old) { await old.unregister(); registered.delete(sc.id); } } catch (e) {}
          const code = sc.world === "MAIN"
            ? "(function(){var c=" + JSON.stringify(String(sc.js || "")) + ";try{window.wrappedJSObject.eval(c)}catch(e){try{var s=document.createElement('script');s.textContent=c;(document.documentElement||document).appendChild(s);s.remove()}catch(_){}}})()"
            : String(sc.js || "");
          const h = await browser.contentScripts.register({
            matches: sc.matches && sc.matches.length ? sc.matches : ["<all_urls>"], js: [{ code }],
            runAt: sc.runAt || "document_start", allFrames: sc.allFrames !== false, matchAboutBlank: true });
          registered.set(sc.id, h);
        }
        return reply(true, registered.size);
      }
      case "unregisterScript": {
        const h = registered.get(m.scriptId); if (h) { await h.unregister(); registered.delete(m.id2); }
        return reply(true, !!h);
      }
      case "removeCookies": {
        let n = 0;
        for (const d of m.domains || []) {
          const list = await browser.cookies.getAll({ domain: d });
          for (const c of list) {
            try { await browser.cookies.remove({ url: (c.secure ? "https://" : "http://") + c.domain.replace(/^\./, "") + c.path, name: c.name, storeId: c.storeId }); n++; } catch (e) {}
          }
        }
        return reply(true, n);
      }
      case "ping": return reply(true, "pong");
    }
    reply(false, null, "unknown op");
  } catch (e) { reply(false, null, String(e)); }
}
connect();
