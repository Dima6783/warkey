"""Собирает docs/WARKEY.pdf из docs/WARKEY.md: python docs/make_pdf.py

Нужны пакеты markdown-it-py и pypdf, а также браузер Edge или Chrome.
Другой браузер можно указать в переменной среды BROWSER.
"""
import html
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse

from markdown_it import MarkdownIt
from pypdf import PdfReader

HERE = pathlib.Path(__file__).resolve().parent
BROWSERS = [r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", r"C:\Program Files\Google\Chrome\Application\chrome.exe",
            "google-chrome", "chromium", "microsoft-edge"]

CSS = """
@page { size: A4; margin: 20mm 19mm 21mm;
  @bottom-left { content: "WARKEY 1.0  ·  Ключ от боя у тебя"; font: 8pt "Segoe UI", "Noto Sans", sans-serif; color: #6b7c80; }
  @bottom-right { content: counter(page); font: 600 9pt "Segoe UI", "Noto Sans", sans-serif; color: #0c4250; } }
@page cover { margin: 0; @bottom-left { content: none } @bottom-right { content: none } }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { margin: 0; font: 10pt/1.5 "Segoe UI", "Noto Sans", sans-serif; color: #1d2b30; }
a { color: #0f6b76; text-decoration: none; }
.cover { page: cover; position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #072b35; color: #f6f2e9; break-after: page; }
.cover img.art { position: absolute; left: 0; top: 0; width: 210mm; height: 176mm; object-fit: cover; object-position: 38% 50%; }
.cover .name { position: absolute; left: 19mm; top: 186mm; font-size: 70pt; line-height: 1; font-weight: 800; letter-spacing: -.02em; }
.cover .slogan { position: absolute; left: 20mm; top: 215mm; font-size: 24pt; line-height: 1.2; font-weight: 600; color: #ff8a66; }
.cover .what { position: absolute; left: 20mm; top: 232mm; width: 120mm; font-size: 12pt; line-height: 1.5; color: #cfe0dd; }
.cover img.lmc { position: absolute; right: 19mm; bottom: 18mm; width: 34mm; }
.cover .ver { position: absolute; left: 20mm; bottom: 18mm; font-size: 10pt; color: #9fb9b8; }
h1 { font-size: 25pt; line-height: 1.15; margin: 0 0 5mm; color: #072b35; letter-spacing: -.01em; }
h2 { break-before: page; font-size: 25pt; line-height: 1.15; margin: 0 0 7mm; color: #072b35; letter-spacing: -.01em; }
h2 span { display: block; font-size: 11pt; font-weight: 600; letter-spacing: 0; color: #d9441f; margin-bottom: 1mm; }
h3 { font-size: 14pt; line-height: 1.25; margin: 8mm 0 2.5mm; color: #0c4250; break-after: avoid; }
p { margin: 0 0 3mm; orphans: 3; widows: 3; }
ul, ol { margin: 0 0 3.5mm; padding-left: 6mm; } li { margin: 0 0 1.2mm; break-inside: avoid; } li p { margin: 0; }
li::marker { color: #d9441f; font-weight: 600; }
table { width: 100%; border-collapse: collapse; margin: 1mm 0 5mm; font-size: 9pt; line-height: 1.4; }
table, tr { break-inside: avoid; } thead { display: table-header-group; } p.intro { break-after: avoid; }
th { text-align: left; vertical-align: bottom; padding: 1.6mm 2.4mm; background: #0c4250; color: #f6f2e9; font-weight: 600; }
td { vertical-align: top; padding: 1.5mm 2.4mm; border-bottom: .25mm solid #d5dcd9; }
tbody tr:nth-child(even) td { background: #f5f2ea; }
code { font: .92em Consolas, "DejaVu Sans Mono", monospace; background: #e9eeea; padding: .1em .3em; border-radius: 1mm; overflow-wrap: anywhere; }
th code { background: none; padding: 0; color: #ffb59f; }
tbody tr:nth-child(even) code { background: #e4e6dc; }
pre { margin: 1mm 0 5mm; padding: 3.5mm 4mm; background: #072b35; color: #e8efe9; border-radius: 1.5mm; white-space: pre-wrap; overflow-wrap: anywhere; break-inside: avoid; tab-size: 4; }
pre code { font-size: 8.4pt; line-height: 1.5; background: none; padding: 0; color: inherit; }
figure { margin: 3mm 0 6mm; break-inside: avoid; } figure img { display: block; width: 100%; border-radius: 1.5mm; }
figcaption { margin-top: 1.5mm; font-size: 8.6pt; color: #5a6b6f; }
.toc { break-before: page; } .toc h1 { margin-bottom: 6mm; }
.toc a { display: flex; align-items: baseline; color: #1d2b30; font-size: 9pt; line-height: 1.42; }
.toc a.l2 { margin-top: 2.2mm; font-size: 11pt; font-weight: 700; color: #072b35; } .toc a.l3 { padding-left: 6mm; }
.toc i { flex: 1; margin: 0 2mm; border-bottom: .25mm dotted #a9b6b5; }
"""


def slug(text):
    """Якорь как на GitHub: ссылки из документа работают и там, и в PDF."""
    return re.sub(r"[^\w\- ]", "", text.lower()).replace(" ", "-")


def build(pages):
    md = MarkdownIt("commonmark").enable("table")
    tokens = md.parse((HERE / "WARKEY.md").read_text(encoding="utf-8"))
    heads = []
    for i, t in enumerate(tokens):
        if t.type == "heading_open":
            text = tokens[i + 1].content
            t.attrSet("id", slug(text))
            if t.tag != "h1":
                heads.append((t.tag, text))
    body = md.renderer.render(tokens, md.options, {})
    body = re.sub(r'<p><img src="([^"]+)" alt="([^"]*)" /></p>', r'<figure><img src="\1"><figcaption>\2</figcaption></figure>', body)
    body = re.sub(r"(<h2[^>]*>)(Часть \d+)\. ", r"\1<span>\2</span>", body)
    body = body.replace("<h1 id=\"warkey-полная-документация\">WARKEY: полная документация</h1>\n<p><strong>Ключ от боя у тебя.</strong></p>", "<h1>С чего начать</h1>", 1)
    body = re.sub(r"<p>(?=(?:(?!</p>).)*:</p>\s*<(?:pre|table|ul|ol))", '<p class="intro">', body, flags=re.S)
    body = re.sub(r'(<pre><code[^>]*>)\t', r"\1", body)
    toc = "".join(f'<a class="l{t[1]}" href="#{slug(x)}">{html.escape(x)}<i></i>{pages.get(slug(x), "")}</a>' for t, x in heads)
    cover = ('<section class="cover"><img class="art" src="img/cover.jpg"><div class="name">WARKEY</div>'
             '<div class="slogan">Ключ от боя у тебя.</div>'
             '<div class="what">Полная документация: игра, карты, модификации, код, сеть, античит и свой сервер</div>'
             '<div class="ver">Версия 1.0, лицензия MIT<br>github.com/Dima6783/warkey</div>'
             '<img class="lmc" src="../brand/lmc-logo-transparent.svg"></section>')
    start, rest = body.split("<h2", 1)
    return (f'<!DOCTYPE html><html lang="ru"><head><meta charset="utf-8"><title>WARKEY: полная документация</title><style>{CSS}</style></head>'
            f'<body>{cover}{start}<nav class="toc"><h1>Содержание</h1>{toc}</nav><h2{rest}</body></html>'), [slug(x) for _, x in heads]


def main():
    browser = next((b for b in [os.environ.get("BROWSER", ""), *BROWSERS] if b and (pathlib.Path(b).is_file() or shutil.which(b))), None)
    if not browser:
        raise SystemExit("Не найден Edge или Chrome. Укажите путь в переменной среды BROWSER")
    page, pdf = HERE / "_doc.html", HERE / "WARKEY.pdf"
    pages = {}
    try:
        for _ in range(3):  # сначала узнаём номера страниц, потом печатаем с ними
            text, ids = build(pages)
            page.write_text(text, encoding="utf-8")
            pdf.unlink(missing_ok=True)
            with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
                subprocess.run([browser, "--headless=new", "--disable-gpu", f"--user-data-dir={profile}", "--no-first-run", "--generate-pdf-document-outline",
                                "--no-pdf-header-footer", f"--print-to-pdf={pdf}", page.as_uri()], check=True, capture_output=True, timeout=180)
            reader = PdfReader(pdf)
            names = reader.named_destinations
            found = {urllib.parse.unquote(k.lstrip("/")): reader.get_destination_page_number(v) + 1 for k, v in names.items()}
            now = {i: found[i] for i in ids if i in found}
            lost = [i for i in ids if i not in found]
            if lost:
                sys.exit(f"Нет в PDF: {lost}")
            if now == pages:
                break
            pages = now
    finally:
        page.unlink(missing_ok=True)
    print(f"{pdf}: страниц {len(reader.pages)}, {pdf.stat().st_size / 1e6:.1f} МБ")


if __name__ == "__main__":
    main()
