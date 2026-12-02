const preview = document.querySelector(".demo-preview");

preview?.addEventListener("click", function showDemo(event) {
  if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  preview.removeEventListener("click", showDemo);

  const video = document.createElement("video");
  video.className = "demo-video";
  video.controls = true;
  video.playsInline = true;
  video.preload = "none";
  video.poster = preview.querySelector("img").src;
  video.setAttribute("aria-label", preview.dataset.videoLabel);
  video.addEventListener("error", () => {
    const focused = document.activeElement === video;
    video.replaceWith(preview);
    if (focused) preview.focus();
  }, { once: true });

  preview.replaceWith(video);
  video.src = preview.href;
  video.focus({ preventScroll: true });
  video.play().catch(() => {
    // The native controls remain available if playback requires another gesture.
  });
});
