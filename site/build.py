"""Build the project page from the repo (called by site/default.nix).

Fills the placeholders in site/index.html from files in the repo, so the
page cannot drift from the code:

  {{EXCERPT}} / {{EXCERPT_LINK}}  config excerpt, located by site/excerpt.json
  {{KEYBINDS}}                    Umbriel bind reference (my.umbriel.keybindDocs)
  {{CHANGES}}                     latest entries under CHANGELOG.md's Unreleased
  {{REV}} / {{REV_SHORT}}         the commit the page was built from
  <img data-shot="name" ...>      screenshots from assets/screenshots/, with a
                                  1280px thumbnail plus the full file for zoom

Any anchor that no longer matches, or placeholder left unfilled, fails the
build.
"""

import argparse
import html
import json
import re
import shutil
import sys
from collections import OrderedDict
from pathlib import Path

from PIL import Image

GH = "https://github.com/sroberts/quartermaster"
THUMB_WIDTH = 1280


def fail(msg):
    sys.exit(f"site build: {msg}")


def esc(s):
    return html.escape(s, quote=True)


def code_inline(s):
    """Escape text and turn `backticks` into <code>."""
    parts = s.split("`")
    return "".join(
        f"<code>{esc(p)}</code>" if i % 2 else esc(p) for i, p in enumerate(parts)
    )


# ── Config excerpt ──────────────────────────────────────────────────────────


def highlight(line):
    stripped = line.lstrip()
    indent = line[: len(line) - len(stripped)]
    if stripped.startswith("#"):
        return f'{esc(indent)}<span class="c">{esc(stripped)}</span>'
    out = esc(line)
    out = re.sub(r"(&quot;.*?&quot;)", r'<span class="s">\1</span>', out)
    out = re.sub(
        r"^(\s*)([A-Za-z_][\w.-]*)(\s=)", r'\1<span class="k">\2</span>\3', out
    )
    out = re.sub(r"(=\s)(\d+|true|false)(;)", r'\1<span class="n">\2</span>\3', out)
    return out


def excerpt(repo, spec, rev):
    path = spec["file"]
    lines = (repo / path).read_text().split("\n")
    chunks = []
    for anchor, count in spec["show"]:
        hits = [i for i, l in enumerate(lines) if l.strip().startswith(anchor)]
        if len(hits) != 1:
            fail(f"excerpt anchor {anchor!r} matches {len(hits)} lines in {path}")
        chunks.append((hits[0], hits[0] + count))
    for (_, end), (start, _) in zip(chunks, chunks[1:]):
        if start < end:
            fail(f"excerpt chunks overlap in {path}; update site/excerpt.json")
    shown = [l for a, b in chunks for l in lines[a:b] if l.strip()]
    pad = min(len(l) - len(l.lstrip()) for l in shown)
    out = []
    for n, (a, b) in enumerate(chunks):
        if n and a > chunks[n - 1][1]:
            gap = a - chunks[n - 1][1]
            out.append(
                f'<span class="l fold"><b>{chunks[n - 1][1] + 1}</b>⋯ {gap} lines</span>'
            )
        for i in range(a, b):
            out.append(f'<span class="l"><b>{i + 1}</b>{highlight(lines[i][pad:])}</span>')
    first, last = chunks[0][0] + 1, chunks[-1][1]
    link = f"{GH}/blob/{rev}/{path}#L{first}-L{last}"
    return "\n".join(out), link


# ── Keybinds ────────────────────────────────────────────────────────────────

KEY_NAMES = [
    (r"\bMod\b", "Super"),
    (r"\bSlash\b", "/"),
    (r"\bGrave\b", "`"),
    (r"\bReturn\b", "Enter"),
]


def pretty_keys(keys):
    for pat, rep in KEY_NAMES:
        keys = re.sub(pat, rep, keys)
    return keys


def keybinds(entries):
    groups = OrderedDict()
    for e in entries:
        groups.setdefault(e["category"], []).append(e)
    out = []
    for cat, items in groups.items():
        rows = "\n".join(
            f'<li><span>{esc(e["title"])}</span><kbd>{esc(pretty_keys(e["keys"]))}</kbd></li>'
            for e in items
        )
        out.append(f'<div class="kb-group"><h3>{esc(cat)}</h3><ul>\n{rows}\n</ul></div>')
    return "\n".join(out), len(entries)


# ── Changelog ───────────────────────────────────────────────────────────────


def changes(repo, limit=4):
    text = (repo / "CHANGELOG.md").read_text()
    m = re.search(r"^## \[Unreleased\]\n(.*?)(?=^## )", text, re.S | re.M)
    if not m:
        fail("no '## [Unreleased]' section in CHANGELOG.md")
    items = []
    for line in m.group(1).splitlines():
        t = re.match(r"- \*\*(.+?)\*\*", line)
        if not t:
            continue
        title = t.group(1)
        pr = re.search(r"\(`?#(\d+)`?\)", title)
        title = re.sub(r"\s*\(`?#\d+`?\)", "", title).strip()
        href = f"{GH}/pull/{pr.group(1)}" if pr else f"{GH}/blob/main/CHANGELOG.md"
        label = f"#{pr.group(1)}" if pr else "CHANGELOG"
        items.append(
            f'<li><a href="{href}">{code_inline(title)}</a><span>{label}</span></li>'
        )
        if len(items) == limit:
            break
    if not items:
        fail("no entries under '## [Unreleased]' in CHANGELOG.md")
    return "\n".join(items)


# ── Screenshots ─────────────────────────────────────────────────────────────


def shots(page, repo, out):
    src_dir = repo / "assets" / "screenshots"
    dst = out / "assets"
    dst.mkdir(parents=True, exist_ok=True)

    def repl(m):
        attrs = m.group(1)
        name = re.search(r'data-shot="([^"]+)"', attrs).group(1)
        src = src_dir / f"{name}.webp"
        if not src.exists():
            fail(f"screenshot {src} not found")
        shutil.copy(src, dst / src.name)
        with Image.open(src) as im:
            w, h = im.size
            tw = min(THUMB_WIDTH, w)
            th = round(h * tw / w)
            im.resize((tw, th), Image.LANCZOS).save(
                dst / f"{name}-{tw}.webp", "WEBP", quality=82, method=6
            )
        full = f"assets/{name}.webp"
        thumb = f"assets/{name}-{tw}.webp"
        return (
            f'<img data-zoom {attrs} src="{thumb}" '
            f'srcset="{thumb} {tw}w, {full} {w}w" data-full="{full}" '
            f'width="{w}" height="{h}">'
        )

    return re.sub(r"<img data-zoom ([^>]*data-shot=[^>]*)>", repl, page)


# ── Main ────────────────────────────────────────────────────────────────────


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", type=Path, required=True)
    ap.add_argument("--site", type=Path, required=True)
    ap.add_argument("--keybinds", type=Path, required=True)
    ap.add_argument("--rev", required=True)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()

    a.out.mkdir(parents=True)
    page = (a.site / "index.html").read_text()

    spec = json.loads((a.site / "excerpt.json").read_text())
    code, link = excerpt(a.repo, spec, a.rev)
    kb, kb_count = keybinds(json.loads(a.keybinds.read_text()))
    short = a.rev[:7] if a.rev != "main" else "main"
    rev_href = f"{GH}/commit/{a.rev}" if a.rev != "main" else GH

    for key, val in {
        "{{EXCERPT}}": code,
        "{{EXCERPT_LINK}}": link,
        "{{EXCERPT_FILE}}": spec["file"],
        "{{KEYBINDS}}": kb,
        "{{KEYBIND_COUNT}}": str(kb_count),
        "{{CHANGES}}": changes(a.repo),
        "{{REV_HREF}}": rev_href,
        "{{REV_SHORT}}": short,
    }.items():
        if key not in page:
            fail(f"placeholder {key} missing from site/index.html")
        page = page.replace(key, val)
    page = shots(page, a.repo, a.out)
    left = re.findall(r"\{\{[A-Z_]+\}\}", page)
    if left:
        fail(f"unfilled placeholders: {left}")

    (a.out / "index.html").write_text(page)
    for f in ["style.css", "llms.txt"]:
        shutil.copy(a.site / f, a.out / f)
    for f in ["favicon.svg", "social-preview.png"]:
        shutil.copy(a.site / f, a.out / "assets" / f)
    (a.out / ".nojekyll").write_text("")


if __name__ == "__main__":
    main()
