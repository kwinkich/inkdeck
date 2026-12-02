# Inkdeck

A quiet local-first reader for macOS. Open a folder of books, mark a line, come back to it. No account, no cloud.

Site: [inkdeck.space](https://inkdeck.space/en/) · Russian: [README.md](README.md)

**Formats:** PDF, EPUB, DOCX, FB2.
**Looks like:** a black-and-white card catalog. Color is only for highlights.
**Runs on:** macOS 14+, Apple Silicon and Intel (Universal 2).

Download [1.0.0](https://github.com/kwinkich/inkdeck/releases/latest). The installer is unsigned. If Gatekeeper blocks it, see [install](https://inkdeck.space/en/install.html).

```sh
bash scripts/build-app.sh
open dist/Inkdeck.app
```

Library lives in `~/Library/Application Support/Inkdeck/`. Notes stay on the machine.

Keyboard shortcuts use physical keys, so they work in both Russian and English layouts. Press `⇧⌘/`, choose **Help → Keyboard shortcuts**, or click `⌨` on the shelf or in the reader to see the full list.

Not in 1.0: OCR, DRM, Windows, Linux, App Store signing.
