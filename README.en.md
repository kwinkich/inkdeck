# Inkdeck

I read on a Mac and my books are files, mostly FB2 and EPUB. Apple Books won't open
FB2, so for a long time every new book started with a conversion. The notes were
worse: I typed them into Obsidian mid-chapter, and every switch pulled me out of
the book. Inkdeck is the reader I ended up making instead. The first version took
one evening.

EPUB, FB2, PDF and DOCX on one shelf, highlights and notes in the text, and a way
to get those notes out as Markdown.

[Download for Mac](https://inkdeck.space/) · macOS 14+, Apple Silicon and Intel · [Русская версия](README.md)

![Inkdeck shelf](docs/assets/screenshot-shelf-en.png)
![Reading with highlights and notes](docs/assets/screenshot-reader-en.png)

## What it does

- One shelf for EPUB, FB2, PDF and DOCX, with collections
- Highlights and notes inside the text, not in a side panel you forget about
- Search in a book, or across everything on the shelf
- Picks up where you stopped. Night paper mode for late reading
- Notes export to Markdown, TXT or JSON
- English and Russian interface
- Keyboard shortcuts use physical keys, so they work in both layouts

I mostly read economics, which means a lot of highlights I actually want to keep.
That is who this is built for: people with their own library of files who take notes.

## Privacy

No account. No subscription. The app doesn't phone home, and your books and notes
stay in local files under `~/Library/Application Support/Inkdeck/`. MIT licensed,
the code is right here.

## The unsigned installer

The .pkg is not signed by Apple and not notarized. I haven't paid the $99/year for
a Developer ID, so macOS will warn you the first time you open it. The
[install page](https://inkdeck.space/install.html) shows the Gatekeeper step, and
every release lists a SHA-256 so you can check the file before you run it.

If installing unsigned software is a hard no for you, fair enough. I'd rather say
it here than have you find out from the warning dialog.

## What it doesn't do

- Mac only. No iPhone, no Windows, no Linux
- No DRM support, DRM-locked books won't open
- No OCR, scanned PDFs stay scans
- No handwriting on pages
- No sync. Your library is files on your Mac, and moving it is your job

## Build it yourself

```sh
bash scripts/build-app.sh
open dist/Inkdeck.app
```

Swift, Swift Package Manager, one dependency (ZIPFoundation).

## License

MIT.
