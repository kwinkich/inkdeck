(function () {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;

  var glyphs = [".", "+", "*"];
  var canvas = document.createElement("canvas");
  canvas.id = "ascii-snow";
  canvas.setAttribute("aria-hidden", "true");
  document.body.prepend(canvas);
  var ctx = canvas.getContext("2d");
  var flakes = [];
  var width = 0;
  var height = 0;
  var started = 0;

  function resize() {
    width = canvas.width = window.innerWidth;
    height = canvas.height = window.innerHeight;
    var count = Math.min(90, Math.max(28, Math.floor((width * height) / 14000)));
    flakes = [];
    for (var i = 0; i < count; i++) {
      flakes.push({
        x: Math.random(),
        y: Math.random(),
        depth: Math.random(),
        phase: Math.random() * Math.PI * 2,
        glyph: glyphs[i % glyphs.length]
      });
    }
  }

  function frame(now) {
    if (!started) started = now;
    var t = (now - started) / 1000;
    ctx.clearRect(0, 0, width, height);
    ctx.font = "12px ui-monospace, SFMono-Regular, Menlo, Consolas, monospace";
    ctx.textAlign = "center";
    for (var i = 0; i < flakes.length; i++) {
      var f = flakes[i];
      var drift = Math.sin(t * 0.4 + f.phase) * (8 + 15 * f.depth);
      var y = (f.y * height + t * (12 + 32 * f.depth)) % (height + 16);
      var x = f.x * width + drift;
      ctx.globalAlpha = 0.12 + 0.22 * f.depth;
      ctx.fillStyle = "#f2f2f2";
      ctx.fillText(f.glyph, x, y);
    }
    requestAnimationFrame(frame);
  }

  window.addEventListener("resize", resize);
  resize();
  requestAnimationFrame(frame);
})();
