(() => {
  const measurement = "G-WLNG6KCY3L";
  const preference = "inkdeck-analytics";
  const disabled = `ga-disable-${measurement}`;
  const ru = document.documentElement.lang === "ru";
  const watched = new WeakSet();
  let enabled = false;
  let tagAdded = false;

  function readChoice() {
    try { return localStorage.getItem(preference); }
    catch { return null; }
  }

  function gtag() {
    (window.dataLayer ||= []).push(arguments);
  }

  function applyChoice(choice) {
    const allow = choice === "granted" && location.hostname === "inkdeck.space";
    if (allow === enabled) return;
    enabled = allow;
    window[disabled] = !allow;
    if (!allow) {
      gtag("consent", "update", { analytics_storage: "denied" });
      for (const cookie of document.cookie.split(";")) {
        const name = cookie.split("=")[0].trim();
        if (name !== "_ga" && !name.startsWith("_ga_")) continue;
        const expired = `${name}=; Max-Age=0; Path=/`;
        document.cookie = expired;
        document.cookie = `${expired}; Domain=inkdeck.space`;
      }
      return;
    }

    if (!tagAdded) {
      // Consent Mode order matters: denied defaults first, then the
      // visitor's granted choice as an update, then config/page_view.
      gtag("consent", "default", {
        analytics_storage: "denied",
        ad_storage: "denied",
        ad_user_data: "denied",
        ad_personalization: "denied",
      });
      gtag("consent", "update", { analytics_storage: "granted" });
      gtag("js", new Date());
      gtag("config", measurement, {
        allow_google_signals: false,
        allow_ad_personalization_signals: false,
        // Open any page with ?ga_debug=1 to verify events in GA DebugView.
        debug_mode: new URLSearchParams(location.search).has("ga_debug"),
      });
      const script = document.createElement("script");
      script.async = true;
      script.src = `https://www.googletagmanager.com/gtag/js?id=${measurement}`;
      document.head.append(script);
      tagAdded = true;
    } else {
      gtag("consent", "update", { analytics_storage: "granted" });
    }
  }

  function trackDownload(event) {
    if (!enabled || (event.type === "auxclick" && event.button !== 1)) return;
    const link = event.target.closest("a[href]");
    if (!link) return;
    const url = new URL(link.href);
    const pageLanguage = document.documentElement.lang;
    if (url.origin === "https://github.com" &&
        /^\/kwinkich\/inkdeck\/releases\/download\/[^/]+\/[^/]+\.pkg$/.test(url.pathname)) {
      gtag("event", "download_click", {
        link_url: url.origin + url.pathname,
        page_language: pageLanguage,
        transport_type: "beacon",
      });
      return;
    }
    // Other exits that matter for a free product: GitHub code/releases
    // and the demo-books archive. Enhanced measurement click events
    // were not showing up, so send these explicitly.
    if (url.origin === "https://github.com" &&
        /^\/kwinkich\/inkdeck(\/|$)/.test(url.pathname)) {
      gtag("event", "github_click", {
        link_url: url.origin + url.pathname,
        page_language: pageLanguage,
        transport_type: "beacon",
      });
    } else if (url.origin === location.origin &&
               /\.zip$/.test(url.pathname)) {
      gtag("event", "demo_books_click", {
        link_url: url.origin + url.pathname,
        page_language: pageLanguage,
        transport_type: "beacon",
      });
    }
  }

  document.addEventListener("click", trackDownload);
  document.addEventListener("auxclick", trackDownload);
  document.addEventListener("playing", ({ target }) => {
    if (!enabled || !target.matches(".demo-video") || watched.has(target)) return;
    watched.add(target);
    gtag("event", "demo_play", { video_language: document.documentElement.lang });
  }, true);

  function showChoices(returnFocus) {
    if (document.querySelector(".analytics-notice")) return;
    const notice = document.createElement("aside");
    notice.className = "analytics-notice";
    notice.setAttribute("aria-label", ru ? "Настройки аналитики" : "Analytics preferences");
    notice.innerHTML = ru
      ? `<p>Разрешить аналитику сайта? Она помогает понять, откуда приходят читатели и что они скачивают.
           <a href="/ru/privacy.html#website-analytics">Подробнее</a></p>
         <div class="actions">
           <button class="btn" type="button" value="denied">Не разрешать</button>
           <button class="btn" type="button" value="granted">Разрешить</button>
         </div>`
      : `<p>Allow website analytics? It helps us see where readers come from and what they download.
           <a href="/privacy.html#website-analytics">Learn more</a></p>
         <div class="actions">
           <button class="btn" type="button" value="denied">Don’t allow</button>
           <button class="btn" type="button" value="granted">Allow</button>
         </div>`;
    for (const button of notice.querySelectorAll("button")) {
      button.addEventListener("click", () => {
        try { localStorage.setItem(preference, button.value); }
        catch { /* The choice still applies on this page. */ }
        applyChoice(button.value);
        notice.remove();
        returnFocus?.focus();
      });
    }
    document.body.append(notice);
    if (returnFocus) notice.querySelector("button").focus();
  }

  const choice = readChoice();
  if (choice === "granted" || choice === "denied") applyChoice(choice);
  else showChoices();

  document.querySelector("[data-analytics-settings]")?.addEventListener("click", (event) => {
    showChoices(event.currentTarget);
  });
  window.addEventListener("storage", (event) => {
    if (event.key !== preference) return;
    applyChoice(event.newValue);
    if (event.newValue) document.querySelector(".analytics-notice")?.remove();
  });
})();
