(() => {
  const preferenceKey = "inkdeck-language";

  function remember(language) {
    try {
      localStorage.setItem(preferenceKey, language);
    } catch {
      // The language links still work when storage is disabled.
    }
  }

  document.addEventListener("click", (event) => {
    const link = event.target.closest(".lang a[lang]");
    if (link) remember(link.lang);
  });

  if (!document.currentScript.hasAttribute("data-auto-language")) return;

  const current = new URL(location.href);
  if (current.searchParams.get("lang") === "ru") {
    remember("ru");
    return;
  }

  let preferred;
  try {
    preferred = localStorage.getItem(preferenceKey);
  } catch {
    // Fall back to the browser language.
  }

  const browserLanguage = (navigator.language || "").toLowerCase().split("-")[0];
  if ((preferred || browserLanguage) === "ru") return;

  const english = new URL("en/", current);
  english.search = current.search;
  english.hash = current.hash;
  location.replace(english.href);
})();
