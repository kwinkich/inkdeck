(() => {
  const preferenceKey = "inkdeck-language";

  function remember(language) {
    try {
      localStorage.setItem(preferenceKey, language);
    } catch {
      // The language links still work when storage is disabled.
    }
  }

  function russianPath(pathname) {
    if (pathname === "/" || pathname === "/index.html") return "/ru/";
    if (pathname.startsWith("/ru/")) return pathname;
    if (pathname === "/install.html" || pathname === "/privacy.html") return `/ru${pathname}`;
    if (pathname.startsWith("/press/")) return "/ru/press/";
    if (pathname.startsWith("/guides/")) return `/ru${pathname}`;
    return "/ru/";
  }

  function englishPath(pathname) {
    if (pathname === "/ru/" || pathname === "/ru/index.html") return "/";
    if (pathname.startsWith("/ru/install.html")) return "/install.html";
    if (pathname.startsWith("/ru/privacy.html")) return "/privacy.html";
    if (pathname.startsWith("/ru/press/")) return "/press/";
    if (pathname.startsWith("/ru/guides/")) return pathname.slice(3);
    return "/";
  }

  document.addEventListener("click", (event) => {
    const link = event.target.closest(".lang a[lang]");
    if (link) remember(link.lang);
  });

  const current = new URL(location.href);
  const requested = current.searchParams.get("lang");

  if (requested === "ru") {
    remember("ru");
    if (!current.pathname.startsWith("/ru/")) {
      location.replace(russianPath(current.pathname) + current.hash);
    }
    return;
  }

  if (requested === "en") {
    remember("en");
    if (current.pathname.startsWith("/ru/")) {
      location.replace(englishPath(current.pathname) + current.hash);
    }
    return;
  }

  if (!document.currentScript.hasAttribute("data-auto-language")) return;

  let preferred;
  try {
    preferred = localStorage.getItem(preferenceKey);
  } catch {
    // Fall back to the browser language.
  }

  const browserLanguage = (navigator.language || "").toLowerCase().split("-")[0];
  if ((preferred || browserLanguage) !== "ru") return;
  if (current.pathname.startsWith("/ru/")) return;

  location.replace("/ru/" + current.hash);
})();
