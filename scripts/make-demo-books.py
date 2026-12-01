#!/usr/bin/env python3
"""Build a small public-domain demo library for screenshots and first-run testing.

The books are short excerpts from works that are in the public domain. They are
not complete editions; each file contains two or three sections, enough to try
navigation, search, highlights and notes in Inkdeck.
"""

from __future__ import annotations

import argparse
import html
import json
import os
import shutil
import subprocess
import sys
import tempfile
import uuid
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def x(value: str) -> str:
    return html.escape(value, quote=True)


def write_epub(path: Path, title: str, author: str, year: str, chapters: list[tuple[str, list[str]]]) -> None:
    book_id = f"urn:uuid:{uuid.uuid5(uuid.NAMESPACE_URL, 'inkdeck-demo-' + title)}"
    manifest = []
    spine = []
    navpoints = []
    for index, (chapter_title, _) in enumerate(chapters, start=1):
        manifest.append(f'<item id="ch{index}" href="ch{index}.xhtml" media-type="application/xhtml+xml"/>')
        spine.append(f'<itemref idref="ch{index}"/>')
        navpoints.append(
            f'<navPoint id="nav{index}" playOrder="{index}">'
            f'<navLabel><text>{x(chapter_title)}</text></navLabel>'
            f'<content src="ch{index}.xhtml"/></navPoint>'
        )
    opf = f'''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="bookid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>{x(title)}</dc:title>
    <dc:creator>{x(author)}</dc:creator>
    <dc:date>{x(year)}</dc:date>
    <dc:identifier id="bookid">{book_id}</dc:identifier>
    <dc:language>ru</dc:language>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="css" href="style.css" media-type="text/css"/>
    {"".join(manifest)}
  </manifest>
  <spine toc="ncx">
    {"".join(spine)}
  </spine>
</package>'''
    ncx = f'''<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="{book_id}"/></head>
  <docTitle><text>{x(title)}</text></docTitle>
  <navMap>{"".join(navpoints)}</navMap>
</ncx>'''
    container = '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>'''
    css = '''body { font-family: Georgia, serif; line-height: 1.55; margin: 6%; }
h1 { font-size: 1.45em; line-height: 1.2; margin: 0 0 1.2em; }
h2 { font-size: 1.12em; margin: 1.8em 0 .7em; }
p { margin: 0 0 .85em; text-align: justify; }
blockquote { margin: 1.2em 0; padding-left: 1em; border-left: 2px solid #999; }
'''
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr("mimetype", "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        zf.writestr("META-INF/container.xml", container)
        zf.writestr("OEBPS/content.opf", opf)
        zf.writestr("OEBPS/toc.ncx", ncx)
        zf.writestr("OEBPS/style.css", css)
        for index, (chapter_title, paragraphs) in enumerate(chapters, start=1):
            body = "".join(f"<p>{x(p)}</p>" for p in paragraphs)
            page = f'''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>{x(chapter_title)}</title><link rel="stylesheet" href="style.css"/></head>
<body><h1>{x(chapter_title)}</h1>{body}</body>
</html>'''
            zf.writestr(f"OEBPS/ch{index}.xhtml", page)


def write_fb2(path: Path, title: str, author: str, year: str, sections: list[tuple[str, list[str]]]) -> None:
    first, last = (author.split(" ", 1) + [""])[:2]
    body = "".join(
        f"<section><title><p>{x(section_title)}</p></title>"
        + "".join(f"<p>{x(p)}</p>" for p in paragraphs)
        + "</section>"
        for section_title, paragraphs in sections
    )
    document = f'''<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
  <description>
    <title-info>
      <genre>prose_classic</genre>
      <author><first-name>{x(first)}</first-name><last-name>{x(last)}</last-name></author>
      <book-title>{x(title)}</book-title>
      <date value="{x(year)}">{x(year)}</date>
      <lang>ru</lang>
    </title-info>
    <document-info>
      <author><nickname>Inkdeck</nickname></author>
      <program-used>Inkdeck demo library</program-used>
      <date value="2026-12-01">2026</date>
      <id>{uuid.uuid5(uuid.NAMESPACE_URL, 'inkdeck-demo-' + title)}</id>
      <version>1.0</version>
    </document-info>
  </description>
  <body>{body}</body>
</FictionBook>'''
    path.write_text(document, encoding="utf-8")


def write_docx(path: Path, title: str, author: str, year: str, paragraphs: list[str]) -> None:
    html_doc = f'''<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>{x(title)}</title>
<meta name="author" content="{x(author)}"></head>
<body><h1>{x(title)}</h1>{"".join(f"<p>{x(p)}</p>" for p in paragraphs)}</body></html>'''
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "source.html"
        source.write_text(html_doc, encoding="utf-8")
        subprocess.run(
            ["/usr/bin/textutil", "-convert", "docx", "-format", "html", "-output", str(path), str(source)],
            check=True,
        )
        # textutil keeps the creator but drops the title and creation date.
        rewritten = Path(tmp) / "rewritten.docx"
        with zipfile.ZipFile(path) as zin, zipfile.ZipFile(rewritten, "w", zipfile.ZIP_DEFLATED) as zout:
            for item in zin.infolist():
                data = zin.read(item.filename)
                if item.filename == "docProps/core.xml":
                    text = data.decode("utf-8")
                    extra = (f"<dc:title>{x(title)}</dc:title>"
                             f'<dcterms:created xsi:type="dcterms:W3CDTF">{year}-01-01T00:00:00Z</dcterms:created>')
                    text = text.replace("</cp:coreProperties>", extra + "</cp:coreProperties>")
                    data = text.encode("utf-8")
                zout.writestr(item, data)
        shutil.move(str(rewritten), str(path))


def write_pdf(path: Path, title: str, author: str, year: str, pages: list[tuple[str, list[str]]]) -> None:
    payload = {
        "title": title,
        "author": author,
        "year": year,
        "pages": [{"heading": heading, "paragraphs": paragraphs} for heading, paragraphs in pages],
    }
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False)
        config = handle.name
    try:
        subprocess.run(
            ["swift", str(ROOT / "scripts" / "make-demo-pdf.swift"), config, str(path)],
            check=True,
        )
    finally:
        os.unlink(config)


BOOKS = [
    {
        "kind": "epub",
        "file": "Преступление и наказание.epub",
        "title": "Преступление и наказание",
        "author": "Фёдор Достоевский",
        "year": "1866",
        "chapters": [
            ("Часть первая. I", [
                "В начале июля, в чрезвычайно жаркое время, под вечер, один молодой человек вышел из своей каморки, которую нанимал от жильцов в С-м переулке, на улицу и медленно, как бы в нерешимости, отправился к К-ну мосту.",
                "Он благополучно избегнул встречи с своею хозяйкой на лестнице. Каморка его приходилась под самою кровлей высокого пятиэтажного дома и походила более на шкаф, чем на квартиру.",
                "На улице жара стояла страшная, к тому же духота, толкотня, всюду извёстка, леса, кирпич, пыль и та особенная летняя вонь, столь известная каждому петербуржцу, не имеющему возможности нанять дачу, — всё это разом неприятно потрясло и без того уже расстроенные нервы юноши.",
            ]),
            ("Часть первая. II", [
                "Раскольников был не то чтобы трус, но он уже давно был в раздражённом и напряжённом состоянии, похожем на ипохондрию.",
                "Он был задавлен бедностью; но стеснённое положение его перестало в последнее время даже тяготить его. Обычные же дела его совсем прекратились.",
            ]),
            ("Часть первая. III", [
                "Письмо матери было для него целым событием. Он прочёл его два раза и долго потом сидел молча.",
                "В письме было много такого, что требовало ответа, и много такого, о чём нельзя было написать.",
            ]),
        ],
    },
    {
        "kind": "epub",
        "file": "Война и мир. Том I.epub",
        "title": "Война и мир. Том I",
        "author": "Лев Толстой",
        "year": "1869",
        "chapters": [
            ("Часть первая. I", [
                "— Ну, князь, Генуя и Лукка стали не больше как поместьями фамилии Бонапарте. Нет, я вас предупреждаю, что, ежели вы мне не скажете, что это война, а что всё это так, одна комедия, то я вас больше не знаю, вы мне больше не друг.",
                "Это было сказано на французском языке, на котором говорили в доме Анны Павловны Шерер.",
                "Анна Павловна, несмотря на свои сорок лет, была полна оживления и увлечения.",
            ]),
            ("Часть первая. II", [
                "Гостиная Анны Павловны начала понемногу наполняться. Приехала высшая знать Петербурга.",
                "Всё было прилично, спокойно и согласно с требованиями света.",
            ]),
            ("Часть первая. III", [
                "Князь Андрей Болконский вошёл в гостиную с усталым, скучающим взглядом.",
                "Он был небольшого роста, весьма красивый молодой человек с определёнными и сухими чертами.",
            ]),
        ],
    },
    {
        "kind": "fb2",
        "file": "Дама с собачкой.fb2",
        "title": "Дама с собачкой",
        "author": "Антон Чехов",
        "year": "1899",
        "sections": [
            ("I", [
                "Говорили, что на набережной появилось новое лицо: дама с собачкой. Дмитрий Дмитриевич Гуров, живший в Ялте уже две недели и привыкший тут, тоже стал интересоваться новыми лицами.",
                "Он гулял и смотрел на даму, и она ему понравилась.",
            ]),
            ("II", [
                "Они познакомились. Собачка была невелика, белая, с острыми ушами.",
                "— Вы давно в Ялте? — спросил Гуров.",
                "— Около двух недель.",
            ]),
            ("III", [
                "Потом они долго сидели на скамейке и молчали. Было тихо и тепло.",
                "Всё было как во сне.",
            ]),
        ],
    },
    {
        "kind": "fb2",
        "file": "Евгений Онегин.fb2",
        "title": "Евгений Онегин",
        "author": "Александр Пушкин",
        "year": "1833",
        "sections": [
            ("Глава первая", [
                "Мой дядя самых честных правил, / Когда не в шутку занемог, / Он уважать себя заставил / И лучше выдумать не мог.",
                "Его пример другим наука; / Но, боже мой, какая скука / С больным сидеть и день и ночь, / Не отходя ни шагу прочь!",
            ]),
            ("Глава вторая", [
                "Деревня, где скучал Евгений, / Была прелестный уголок; / Там друг невинных наслаждений / Благословить бы небо мог.",
                "Онегин жил анахоретом; / В седьмом часу вставал он летом / И отправлялся налегке / К бегущей под горой реке.",
            ]),
        ],
    },
    {
        "kind": "pdf",
        "file": "Герой нашего времени.pdf",
        "title": "Герой нашего времени",
        "author": "Михаил Лермонтов",
        "year": "1840",
        "pages": [
            ("Бэла. I", [
                "Я ехал на перекладных из Тифлиса. Вся поклажа моей тележки состояла из одного небольшого чемодана, который до половины был набит путевыми записками о Грузии.",
                "Уж солнце начинало прятаться за снеговой хребет, когда я въехал в Койшаурскую долину. Осетин-извозчик неутомимо погонял лошадей, чтобы до наступления ночи взобраться на Койшаурскую гору.",
            ]),
            ("Бэла. II", [
                "Налево чернело глубокое ущелье; за ним и впереди нас тёмно-синие вершины гор, изрытые морщинами, покрытые слоями снега, рисовались на бледном небосклоне.",
                "Воздух был редок и чист, как поцелуй ребёнка.",
            ]),
            ("Максим Максимыч", [
                "Мы расстались дружески. Я сел в тележку, и лошади понеслись.",
                "Долго ещё, при каждом звуке, я оборачивался назад, но дорога уже была пуста.",
            ]),
        ],
    },
    {
        "kind": "docx",
        "file": "Ревизор.docx",
        "title": "Ревизор",
        "author": "Николай Гоголь",
        "year": "1836",
        "paragraphs": [
            "Я пригласил вас, господа, с тем, чтобы сообщить вам пренеприятное известие: к нам едет ревизор.",
            "Городничий. Признаюсь, я как будто предчувствовал: сегодня мне всю ночь снились какие-то две необыкновенные крысы.",
            "Аммос Фёдорович. А что, если уж он приедет да не с тем, чтобы наказать, а чтобы жениться на моей дочери?",
            "Городничий. Ну, уж ты, Аммос Фёдорович, не лезь в чужой огород.",
            "Вся эта сцена — начало комедии, в которой каждый видит то, чего боится больше всего.",
        ],
    },
]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(ROOT / "demo"))
    parser.add_argument("--zip", default=str(ROOT / "docs" / "downloads" / "inkdeck-demo-library.zip"))
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    for book in BOOKS:
        path = out / book["file"]
        if book["kind"] == "epub":
            write_epub(path, book["title"], book["author"], book["year"], book["chapters"])
        elif book["kind"] == "fb2":
            write_fb2(path, book["title"], book["author"], book["year"], book["sections"])
        elif book["kind"] == "docx":
            write_docx(path, book["title"], book["author"], book["year"], book["paragraphs"])
        elif book["kind"] == "pdf":
            write_pdf(path, book["title"], book["author"], book["year"], book["pages"])
        else:
            raise SystemExit(f"unknown kind {book['kind']}")
        print(f"made {path.relative_to(ROOT)}")

    if args.zip:
        archive = Path(args.zip)
        archive.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as zf:
            for book in BOOKS:
                zf.write(out / book["file"], arcname=book["file"])
        print(f"made {archive.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
