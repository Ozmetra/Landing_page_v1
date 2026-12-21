// Ozmetra: anonymous funnel, no cookies. Tells us how many visits each channel brings and how
// many reach the button, the form and a valid request (table web_events, function log_event).
// - No visitor id: "view" is random and new on every page load.
// - Only the channel (campaign or referring site) is kept, in sessionStorage, until the tab closes.
// - Not counted: other hosts (local, previews), automated browsers, Do Not Track / GPC, and our
//   own visits: open ozmetra.com/?interno=1 once per browser to exclude it (?interno=0 undoes it).
window.OzMedir = (() => {
  const URL_ = "https://oobfyooytxscmqkrwemj.supabase.co/rest/v1/rpc/log_event";
  const KEY = "sb_publishable_WlHIirz5kR1zG_LIIwNTRw_or0vUlkf";
  const off = { track() {} };
  const q = new URLSearchParams(location.search);
  let internal = false;
  try {
    if (q.get("interno") === "1") localStorage.setItem("ozmetra-interno", "1");
    if (q.get("interno") === "0") localStorage.removeItem("ozmetra-interno");
    internal = localStorage.getItem("ozmetra-interno") === "1";
  } catch { /* private mode */ }
  if (internal || navigator.webdriver || navigator.doNotTrack === "1" || navigator.globalPrivacyControl
    || !/^(www\.)?ozmetra\.com$/.test(location.hostname) || !window.crypto?.randomUUID) return off;

  const path = location.pathname;
  const page = document.documentElement.dataset.page
    || (path.startsWith("/recursos/") ? "recursos" : null);
  if (!page) return off;

  // Channel of the visit: decided on its first page, reused on the next ones
  const UTM = ["utm_source", "utm_medium", "utm_campaign"];
  let ch = null, entry = true;
  try { ch = JSON.parse(sessionStorage.getItem("ozmetra-canal")); } catch { /* private mode */ }
  if (ch) entry = false;
  else {
    let host = "";
    try { host = new URL(document.referrer).hostname.replace(/^www\./, ""); } catch { /* direct visit */ }
    // Without sessionStorage an internal link still tells us this is not a new visit
    if (host === "ozmetra.com") { entry = false; host = ""; }
    ch = { r: host || null, ...Object.fromEntries(UTM.map((k) => [k, (q.get(k) || "").trim().slice(0, 120) || null])) };
    try { sessionStorage.setItem("ozmetra-canal", JSON.stringify(ch)); } catch { /* private mode */ }
  }

  const view = crypto.randomUUID();
  const sent = new Set();
  function track(event) {
    if (sent.has(event)) return;
    sent.add(event);
    fetch(URL_, {
      method: "POST", keepalive: true,
      headers: { apikey: KEY, "Content-Type": "application/json" },
      body: JSON.stringify({
        p_event: event, p_page: page, p_view: view, p_entry: event === "view" && entry,
        p_lang: document.documentElement.lang || "es", p_article: document.body?.dataset.article || null,
        p_referrer: ch.r, p_utm_source: ch.utm_source, p_utm_medium: ch.utm_medium, p_utm_campaign: ch.utm_campaign,
      }),
    }).catch(() => { /* statistics never get in the way */ });
  }

  track("view");
  // Main button: opens the request form (or, from an article, leads to it)
  document.addEventListener("click", (e) => { if (e.target.closest?.("[data-open-tab], [data-cta]")) track("cta"); });
  document.addEventListener("submit", (e) => { if (e.target.matches?.("[data-prompt]")) track("cta"); }, true);
  // Form started: first real input in a request form
  document.addEventListener("input", (e) => {
    if (e.target.closest?.("[data-waitlist-form], [data-diag-form], [data-call-form]")) track("form_start");
  });
  return { track };
})();
