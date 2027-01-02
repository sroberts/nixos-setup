"""Build the project page from the repo (called by site/default.nix).

Fills the placeholders in site/index.html from files in the repo, so the
page cannot drift from the code:

  {{EXCERPT}} / {{EXCERPT_LINK}}  config excerpt, located by site/excerpt.json
  {{KEYBINDS}}                    Umbriel bind reference (my.umbriel.keybindDocs)
  {{CHANGES}}                     latest entries under CHANGELOG.md's Unreleased
  {{SOFTWARE}}                    links to apps/, tuis/, clis/, custom/, pages
                                  generated from what the host installs
                                  (site/software.nix), sorted by software.json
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


# ── Software pages ──────────────────────────────────────────────────────────

# Home Manager plumbing that lands in home.packages but isn't software.
AUTO_HIDE = re.compile(
    r"(\.desktop$|^dummy-|^hm-session-vars|^home-configuration-reference-manpage$)"
)

PAGES = [
    (
        "apps",
        "Apps",
        "Graphical apps, plus the web apps declared to open in their own windows",
    ),
    ("tuis", "TUIs", "Full-screen terminal interfaces"),
    ("clis", "CLIs", "Command-line tools on the PATH"),
    (
        "custom",
        "Built here",
        "Scripts, packages, modules and a shell plugin written for this repo, "
        "and the system services it turns on",
    ),
    (
        "keys",
        "Keys",
        "Every Umbriel keybind, from the same list that drives the compositor "
        "and its overlay",
    ),
]


def sentence(s):
    """Tidy a meta description: one line, no trailing period, capitalized
    unless it starts with a command-like word (jq-like, nix-ld)."""
    s = re.sub(r"\s+", " ", s or "").strip().rstrip(".")
    first = s.split(" ", 1)[0]
    if re.search(r"[-_./0-9]", first):
        return s
    return s[:1].upper() + s[1:]


def file_href(rev, path):
    kind = "blob" if Path(path).suffix else "tree"
    return f"{GH}/{kind}/{rev}/{path}"


def find_source(repo, name):
    """The repo file that defines a script, by its sh file or its name."""
    sh = f"home/scripts/{name}.sh"
    if (repo / sh).exists():
        return sh
    needles = [f'name = "{name}";', f'writeShellScriptBin "{name}"']
    for f in sorted(repo.rglob("*.nix")):
        if "site" in f.parts:
            continue
        text = f.read_text()
        if any(n in text for n in needles):
            return str(f.relative_to(repo))
    return None


def anchor(s):
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def item(name, version, desc, note, href, path, rev, tag=None, id=None):
    title = f'<a href="{esc(href)}">{esc(name)}</a>' if href else esc(name)
    # A version of 0.0.0 is a placeholder some flakes report; leave it off.
    shown = version if version and version not in ("0.0.0", "0") else ""
    meta = f'<span class="ver">{esc(shown)}</span>' if shown else ""
    if tag:
        meta += f'<span class="tag">{esc(tag)}</span>'
    text = ""
    if desc:
        text += f"<p>{code_inline(desc)}</p>"
    if note:
        text += f'<p class="note">{code_inline(note)}</p>'
    src = (
        f'<a class="path" href="{file_href(rev, path)}">{esc(path)}</a>' if path else ""
    )
    return (
        f'<li id="{anchor(id or name)}"><div class="sw-name">{title}{meta}</div>'
        f'<div class="sw-text">{text}{src}</div></li>'
    )


def group(heading, count_label, rows, extra=""):
    gid = re.sub(r"[^a-z0-9]+", "-", heading.lower()).strip("-")
    return (
        f'  <section class="sec wrap" aria-labelledby="{gid}">\n'
        f'    <div class="rail"><h2 id="{gid}">{esc(heading)}</h2>'
        f"<p>{count_label}</p>{extra}</div>\n"
        f'    <div class="body"><ul class="sw">\n' + "\n".join(rows) + "\n    </ul></div>\n"
        "  </section>"
    )


def plural(n, word):
    return f"{n} {word}{'' if n == 1 else 's'}"


def software(repo, site, data, rev):
    spec = json.loads((site / "software.json").read_text())
    notes = spec.get("notes", {})

    # Everything installed, by name; the system entry wins (it knows its file).
    installed = {}
    for p in data["home"] + data["system"]:
        if AUTO_HIDE.search(p["name"]):
            continue
        prev = installed.get(p["name"])
        if prev is None or (p.get("file") and not prev.get("file")):
            installed[p["name"]] = p
    scripts = {p["name"]: p for p in data["scripts"]}
    own = {p["name"]: p for p in data["own"]}

    placed = {}
    for page, groups in spec["pages"].items():
        for heading, names in groups.items():
            for n in names:
                placed.setdefault(n, []).append(f"{page}/{heading}")
    for n in spec["custom"]:
        placed.setdefault(n, []).append("custom")
    for n in spec["hide"]:
        placed.setdefault(n, []).append("hide")

    twice = {n: w for n, w in placed.items() if len(w) > 1}
    if twice:
        fail(f"site/software.json lists these more than once: {twice}")
    stale = sorted(n for n in placed if n not in installed and n not in scripts)
    if stale:
        fail(f"site/software.json lists packages that are no longer installed: {stale}")
    unsorted = sorted(n for n in installed if n not in placed and n not in scripts)
    if unsorted:
        fail(
            "installed but not sorted in site/software.json (add each to a page "
            f"group, custom, or hide): {unsorted}"
        )
    stale_notes = sorted(n for n in notes if n not in placed and n not in own)
    if stale_notes:
        fail(f"site/software.json has notes for unlisted packages: {stale_notes}")
    descs = spec.get("descriptions", {})
    files = spec.get("files", {})
    for kind, table in (("descriptions", descs), ("files", files)):
        stale_keys = sorted(n for n in table if n not in placed)
        if stale_keys:
            fail(f"site/software.json has {kind} for unlisted packages: {stale_keys}")
    missing_files = sorted(f for f in files.values() if not (repo / f).exists())
    if missing_files:
        fail(f"site/software.json files point at paths that don't exist: {missing_files}")

    def row(n, tag=None):
        p = installed.get(n) or scripts[n]
        path = files.get(n) or p.get("file")
        if tag is None and n in own:
            tag = "packaged here"
        desc = descs.get(n) or sentence(p["description"])
        return item(n, p["version"], desc, notes.get(n), p["homepage"], path, rev, tag)

    pages = {}
    counts = {}

    # Apps, TUIs, CLIs: the curated groups, in the order software.json gives.
    for slug in ["apps", "tuis", "clis"]:
        sections, total = [], 0
        for heading, names in spec["pages"][slug].items():
            sections.append(group(heading, plural(len(names), "package"), [row(n) for n in names]))
            total += len(names)
        if slug == "apps":
            web = sorted(data["webapps"], key=lambda w: w["name"].lower())
            rows = [
                f'<li class="web"><div class="sw-name">{esc(w["name"])}</div></li>'
                for w in web
            ]
            sections.append(
                group(
                    "Web apps",
                    f"{len(web)} sites, each in its own Chromium window; a second launch focuses the open one",
                    rows,
                    f'<a class="path" href="{file_href(rev, "home/webapps.nix")}">home/webapps.nix</a>',
                ).replace('<ul class="sw">', '<ul class="sw sw-web">')
            )
            total += len(web)
        pages[slug] = ("\n\n".join(sections), total)
        counts[slug] = total

    # Built here.
    sections = []
    custom_names = sorted(set(scripts) | set(spec["custom"]))
    rows = []
    for n in custom_names:
        p = installed.get(n) or scripts[n]
        desc = sentence(p["description"]) or notes.get(n)
        if not desc:
            fail(
                f"script {n} has no description: add meta.description where it is "
                "defined, or a note in site/software.json"
            )
        note = notes.get(n) if p["description"] else None
        rows.append(item(n, "", desc, note, "", p.get("file") or find_source(repo, n), rev))
    sections.append(
        group(
            "Helper scripts",
            f"{len(rows)} scripts, each packaged by Nix with its dependencies pinned",
            rows,
        )
    )
    n_custom = len(rows)

    rows = []
    for n, p in sorted(own.items()):
        path = f"pkgs/{n}.nix"
        if not (repo / path).exists():
            path = None
        desc = sentence(p["description"]) or notes.get(n)
        if not desc:
            fail(f"pkgs/{n}.nix has no meta.description and no note in site/software.json")
        note = notes.get(n) if p["description"] else None
        rows.append(item(n, p["version"], desc, note, p["homepage"], path, rev))
    sections.append(
        group(
            "Packaged here",
            f"{len(rows)} derivations not in nixpkgs, as an overlay on every host",
            rows,
            f'<a class="path" href="{file_href(rev, "pkgs")}">pkgs/</a>',
        )
    )
    n_custom += len(rows)

    mods = spec.get("modules", {})
    files = sorted(p.name for p in (repo / "modules").glob("*.nix"))
    missing = [f for f in files if f not in mods]
    gone = [f for f in mods if f not in files]
    if missing or gone:
        fail(f"site/software.json modules out of date: undescribed {missing}, removed {gone}")
    rows = [
        item(f.removesuffix(".nix"), "", mods[f], None, "", f"modules/{f}", rev, id=f"module-{f.removesuffix('.nix')}")
        for f in files
    ]
    sections.append(group("Modules", plural(len(rows), "module"), rows))
    n_custom += len(rows)

    import tomllib

    cat = tomllib.loads((repo / "assets/noctalia-plugins/catalog.toml").read_text())
    rows = []
    for pl in cat.get("plugin", []):
        slug = pl["id"].split("/")[-1]
        rows.append(
            item(pl["name"], pl.get("version", ""), sentence(pl.get("description", "")), None, "",
                 f"assets/noctalia-plugins/{slug}", rev, id=f"plugin-{slug}")
        )
    sections.append(group("Noctalia plugins", plural(len(rows), "plugin") + ", pinned and mounted read-only", rows))
    n_custom += len(rows)

    snotes = spec.get("service_notes", {})
    shide = set(spec.get("hide_services", []))
    names = {s["name"] for s in data["services"]}
    stale = sorted((set(snotes) | shide) - names)
    if stale:
        fail(f"site/software.json names services that are no longer enabled: {stale}")
    rows = []
    for s in sorted(data["services"], key=lambda s: s["name"]):
        if s["name"] in shide:
            continue
        desc = snotes.get(s["name"]) or sentence(s["description"])
        tag = "own module" if s.get("module") else None
        rows.append(item(s["name"], "", desc, None, "", s.get("file"), rev, tag, id=f"service-{s['name']}"))
    sections.append(
        group(
            "System services",
            f"{len(rows)} services this repo turns on, with the file that does it",
            rows,
        )
    )
    n_custom += len(rows)
    pages["custom"] = ("\n\n".join(sections), n_custom)
    counts["custom"] = n_custom
    return pages, counts


def software_pages(site, out, pages, rev_href, short):
    tpl = (site / "software.html").read_text()
    for slug, title, intro in PAGES:
        body, count = pages[slug]
        tabs = "\n".join(
            f'      <a href="../{s}/"{" aria-current=\"page\"" if s == slug else ""}>{esc(t)}</a>'
            for s, t, _ in PAGES
        )
        page = tpl
        for key, val in {
            "{{TITLE}}": esc(title),
            "{{DESCRIPTION}}": esc(f"{intro}, as installed by Quartermaster"),
            "{{SLUG}}": slug,
            "{{TABS}}": tabs,
            "{{COUNT}}": f"{count} entries",
            "{{INTRO}}": esc(intro),
            "{{BODY}}": body,
            "{{REV_HREF}}": rev_href,
            "{{REV_SHORT}}": short,
        }.items():
            if key not in page:
                fail(f"placeholder {key} missing from site/software.html")
            page = page.replace(key, val)
        left = re.findall(r"\{\{[A-Z_]+\}\}", page)
        if left:
            fail(f"unfilled placeholders in {slug}/: {left}")
        (out / slug).mkdir()
        (out / slug / "index.html").write_text(page)


def keys_body(kb, count, rev):
    src = f'<a class="path" href="{file_href(rev, "home/umbriel.nix")}">home/umbriel.nix</a>'
    return (
        '  <section class="sec wrap" aria-labelledby="binds">\n'
        f'    <div class="rail"><h2 id="binds">Umbriel</h2><p>All {count}, read from '
        "<code>bindEntries</code> when the page builds, grouped the way the "
        f"overlay groups them</p>{src}</div>\n"
        f'    <div class="body"><div class="kb">\n{kb}\n    </div></div>\n'
        "  </section>"
    )


def check_links(out):
    """Every relative link and #anchor between the built pages must resolve."""
    ids, pages = {}, list(out.rglob("*.html"))
    for f in pages:
        ids[f] = set(re.findall(r'\sid="([^"]+)"', f.read_text()))
    broken = []
    for f in pages:
        for href in re.findall(r'href="([^"]+)"', f.read_text()):
            if re.match(r"[a-z]+:", href):
                continue
            path, _, frag = href.partition("#")
            target = (f.parent / path).resolve() if path else f
            if target.is_dir():
                target = target / "index.html"
            if not target.exists():
                if target.suffix or path.endswith("/") or not path:
                    broken.append(f"{f.relative_to(out)} -> {href}")
                continue
            if frag and target.suffix == ".html" and frag not in ids.get(target, set()):
                broken.append(f"{f.relative_to(out)} -> {href}")
    if broken:
        fail("broken links between pages: " + ", ".join(sorted(broken)))


def software_summary(counts):
    return "\n".join(
        f'<li><a href="{s}/">{esc(t)}</a><span>{counts[s]} · {esc(i)}</span></li>'
        for s, t, i in PAGES
    )


# ── Main ────────────────────────────────────────────────────────────────────


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", type=Path, required=True)
    ap.add_argument("--site", type=Path, required=True)
    ap.add_argument("--keybinds", type=Path, required=True)
    ap.add_argument("--software", type=Path, required=True)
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
    sw_pages, sw_counts = software(
        a.repo, a.site, json.loads(a.software.read_text()), a.rev
    )
    sw_pages["keys"] = (keys_body(kb, kb_count, a.rev), kb_count)
    sw_counts["keys"] = kb_count

    for key, val in {
        "{{SOFTWARE}}": software_summary(sw_counts),
        "{{EXCERPT}}": code,
        "{{EXCERPT_LINK}}": link,
        "{{EXCERPT_FILE}}": spec["file"],
        "{{CUSTOM_COUNT}}": str(sw_counts["custom"]),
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
    software_pages(a.site, a.out, sw_pages, rev_href, short)
    for f in ["style.css", "llms.txt"]:
        shutil.copy(a.site / f, a.out / f)
    for f in ["favicon.svg", "social-preview.png"]:
        shutil.copy(a.site / f, a.out / "assets" / f)
    (a.out / ".nojekyll").write_text("")
    check_links(a.out)


if __name__ == "__main__":
    main()
