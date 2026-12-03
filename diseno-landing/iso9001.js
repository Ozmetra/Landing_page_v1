// Ozmetra Compliance (/iso-9001/): request tabs and forms. Spanish only.
// The page is built from tools/iso9001.template.html; this only adds behaviour.
(() => {
  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
  const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
  const lang = "es";
  const t = (key) => window.I18N.es[key] ?? key;
  const MSG = {
    emailEmpty: "Escribe tu email para enviarte el presupuesto.",
  };
  const REASONS = {
    licitaciones: "licitaciones públicas",
    cliente: "lo exige un cliente",
    mejora: "ordenar cómo trabajan",
    otro: "otro motivo",
  };

  /* ---------- Nav border on scroll ---------- */
  const nav = $(".nav");
  const sentinel = document.createElement("div");
  sentinel.style.cssText = "position:absolute;top:8px;height:1px;width:1px";
  document.body.prepend(sentinel);
  new IntersectionObserver(([e]) => nav.classList.toggle("is-scrolled", !e.isIntersecting)).observe(sentinel);

  /* ---------- Mobile menu (below 1200px), same as the other pages ---------- */
  const navToggle = $("[data-nav-toggle]");
  if (navToggle) {
    const setMenu = (open) => {
      nav.classList.toggle("is-open", open);
      navToggle.setAttribute("aria-expanded", String(open));
      navToggle.setAttribute("aria-label", t(open ? "aria.menuClose" : "aria.menuOpen"));
    };
    navToggle.addEventListener("click", () => setMenu(!nav.classList.contains("is-open")));
    $$("[data-nav-menu] a").forEach((a) => a.addEventListener("click", () => setMenu(false)));
    document.addEventListener("keydown", (e) => { if (e.key === "Escape" && nav.classList.contains("is-open")) { setMenu(false); navToggle.focus(); } });
    matchMedia("(min-width: 1201px)").addEventListener("change", (e) => { if (e.matches) setMenu(false); });
  }

  /* ---------- Request tabs: quote / call ---------- */
  const group = $("[data-tabs]");
  const thumb = $(".thumb", group);
  const tabButtons = $$("button", group);
  const panels = $$("[data-tabpanel]");
  const place = (btn, animate) => {
    if (!animate) thumb.style.transition = "none";
    thumb.style.width = `${btn.offsetWidth}px`;
    thumb.style.transform = `translateX(${btn.offsetLeft}px)`;
    if (!animate) requestAnimationFrame(() => (thumb.style.transition = ""));
  };
  const selectTab = (value, animate = true) => {
    const btn = tabButtons.find((b) => b.dataset.v === value);
    if (!btn) return;
    tabButtons.forEach((b) => {
      b.setAttribute("aria-pressed", String(b === btn));
      b.setAttribute("aria-selected", String(b === btn));
    });
    panels.forEach((p) => (p.hidden = p.dataset.tabpanel !== value));
    place(btn, animate);
  };
  tabButtons.forEach((b) => b.addEventListener("click", () => selectTab(b.dataset.v)));
  const init = () => place(tabButtons.find((b) => b.getAttribute("aria-pressed") === "true"), false);
  new ResizeObserver(init).observe(group);
  document.fonts?.ready.then(init);
  $$("[data-open-tab]").forEach((a) => a.addEventListener("click", () => selectTab(a.dataset.openTab)));

  /* ---------- Forms ---------- */
  const { send, attribution, callAttribution } = window.OzForms;
  function setLoading(btn, on) {
    btn.disabled = on;
    const label = $(".btn-label", btn);
    if (on) {
      btn.dataset.label = label.innerHTML;
      label.innerHTML = `<span class="spinner" aria-hidden="true"></span>${t("sending")}`;
    } else if (btn.dataset.label) {
      label.innerHTML = btn.dataset.label;
    }
  }
  const fieldError = (input, errEl, text) => {
    input.setAttribute("aria-invalid", "true");
    errEl.textContent = text;
    input.focus();
  };
  const clearError = (input, errEl) => { input.removeAttribute("aria-invalid"); errEl.textContent = ""; };

  const iso = $("[data-iso]");
  const isoForm = $("[data-iso-form]");
  isoForm.addEventListener("submit", async (e) => {
    e.preventDefault();
    const email = $("#iso-email"), err = $("#iso-email-err"), btn = $("button[type=submit]", isoForm);
    const v = email.value.trim();
    if (!EMAIL_RE.test(v)) return fieldError(email, err, v ? t("err.emailBad") : MSG.emailEmpty);
    clearError(email, err);
    const consent = $("[name=consent]", isoForm), consentErr = $("#iso-consent-err");
    clearError(consent, consentErr);
    if (!consent.checked) return fieldError(consent, consentErr, t("err.consent"));
    // first_prompt keeps why they need the ISO plus their note (500 characters at most)
    const note = $("#iso-note").value.trim();
    const prompt = `Motivo: ${REASONS[$("#iso-reason").value] || "otro motivo"}${note ? `. ${note}` : ""}`.slice(0, 500);
    setLoading(btn, true);
    try {
      // On rows with source = 'iso9001', quiz_size is the company size (s: under 10, m: 10 to 100, l: over 100)
      await send("join_waitlist", {
        p_email: v, p_company: $("#iso-company").value, p_role: "other", p_lang: lang,
        p_quiz_phase: "", p_quiz_size: $("#iso-size").value, p_quiz_pain: "",
        p_source: "iso9001", p_consent: true, p_prompt: prompt,
      }, attribution("iso9001"));
    } catch {
      setLoading(btn, false);
      consentErr.textContent = t("err.send");
      return;
    }
    iso.classList.add("is-done");
  });

  const call = $("[data-call]");
  const callForm = $("[data-call-form]");
  callForm.addEventListener("submit", async (e) => {
    e.preventDefault();
    const name = $("#call-name"), nameErr = $("#call-name-err");
    const phone = $("#call-phone"), phoneErr = $("#call-phone-err");
    const btn = $("button[type=submit]", callForm);
    clearError(name, nameErr);
    clearError(phone, phoneErr);
    const digits = phone.value.replace(/[\s\-().]/g, "");
    if (!name.value.trim()) return fieldError(name, nameErr, t("err.name"));
    if (!/^\d{6,15}$/.test(digits)) return fieldError(phone, phoneErr, t("err.phone"));
    const consent = $("[name=consent]", callForm), consentErr = $("#call-consent-err");
    clearError(consent, consentErr);
    if (!consent.checked) return fieldError(consent, consentErr, t("err.consent"));
    setLoading(btn, true);
    try {
      await send("request_call", {
        p_name: name.value.trim(), p_phone_prefix: $("[name=prefix]", callForm).value, p_phone: digits,
        p_slot: $("#call-slot").value, p_lang: lang, p_consent: true,
      }, callAttribution("iso9001"));
    } catch {
      setLoading(btn, false);
      consentErr.textContent = t("err.send");
      return;
    }
    call.classList.add("is-done");
  });
})();
