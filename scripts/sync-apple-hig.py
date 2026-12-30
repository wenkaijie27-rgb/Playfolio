#!/usr/bin/env python3
"""Download official Apple macOS Human Interface Guidelines chapters into docs/apple-hig/."""

from __future__ import annotations

import datetime as dt
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "docs" / "apple-hig"
API_BASE = "https://developer.apple.com/tutorials/data/design/human-interface-guidelines"
WEB_BASE = "https://developer.apple.com/design/human-interface-guidelines"

CHAPTER_GROUPS: list[tuple[str, list[str]]] = [
    (
        "Platform & Foundations",
        [
            "designing-for-macos",
            "app-icons",
            "materials",
            "dark-mode",
            "color",
            "layout",
            "typography",
            "sf-symbols",
            "accessibility",
            "writing",
        ],
    ),
    (
        "Layout, Navigation & Windows",
        [
            "sidebars",
            "tab-bars",
            "segmented-controls",
            "toolbars",
            "windows",
            "sheets",
            "popovers",
            "alerts",
            "searching",
        ],
    ),
    (
        "Menus & Controls",
        [
            "menus",
            "the-menu-bar",
            "dock-menus",
            "context-menus",
            "status-bars",
            "buttons",
            "toggles",
            "pickers",
        ],
    ),
    (
        "Patterns",
        [
            "settings",
            "focus-and-selection",
            "undo-and-redo",
            "onboarding",
            "offering-help",
        ],
    ),
]

QUICK_LOOKUP: list[tuple[str, str]] = [
    ("App Icon / Dock / Liquid Glass appearances", "app-icons.md, materials.md, dark-mode.md"),
    ("Main window or Settings sidebar", "sidebars.md, focus-and-selection.md, layout.md"),
    ("In-page tabs or mode switchers", "tab-bars.md, segmented-controls.md, pickers.md"),
    ("Toolbar buttons and spacing", "toolbars.md, buttons.md, sf-symbols.md"),
    ("Menu bar, Dock menu, context menus, status bar", "the-menu-bar.md, menus.md, dock-menus.md, context-menus.md, status-bars.md"),
    ("Settings window & search", "settings.md, searching.md, toggles.md, undo-and-redo.md"),
    ("Sheets, popovers, alerts, overlays", "windows.md, sheets.md, popovers.md, alerts.md"),
    ("Copywriting, l10n, VoiceOver, contrast", "writing.md, accessibility.md, color.md, typography.md"),
    ("Onboarding & Help menu", "onboarding.md, offering-help.md"),
]


def extract_inline(items: list[dict] | None, refs: dict) -> str:
    if not items:
        return ""
    parts: list[str] = []
    for item in items:
        kind = item.get("type", "")
        if kind == "text":
            parts.append(item.get("text", ""))
        elif kind == "strong":
            parts.append(f"**{extract_inline(item.get('inlineContent'), refs)}**")
        elif kind == "emphasis":
            parts.append(f"*{extract_inline(item.get('inlineContent'), refs)}*")
        elif kind == "codeVoice":
            parts.append(f"`{item.get('code', '')}`")
        elif kind == "reference":
            ident = item.get("identifier", "")
            ref = refs.get(ident, {})
            title = item.get("overridingTitle") or ref.get("title") or ident.rsplit("/", 1)[-1]
            url = ref.get("url", "")
            if url.startswith("/"):
                url = f"https://developer.apple.com{url}"
            if url:
                parts.append(f"[{title}]({url})")
            else:
                parts.append(str(title))
        elif kind == "newTerm":
            parts.append(f"*{extract_inline(item.get('inlineContent'), refs)}*")
        elif "inlineContent" in item:
            parts.append(extract_inline(item.get("inlineContent"), refs))
    return "".join(parts)


def render_blocks(blocks: list[dict] | None, refs: dict, out: list[str], indent: str = "") -> None:
    if not blocks:
        return
    for block in blocks:
        kind = block.get("type", "")
        if kind == "heading":
            level = min(6, max(2, int(block.get("level", 2))))
            text = block.get("text", "").strip()
            if text:
                out.append(f"{'#' * level} {text}")
                out.append("")
        elif kind == "paragraph":
            text = extract_inline(block.get("inlineContent"), refs).strip()
            if text:
                out.append(f"{indent}{text}")
                out.append("")
        elif kind == "unorderedList":
            for item in block.get("items", []):
                content = item.get("content", [])
                first = True
                for sub in content:
                    if sub.get("type") == "paragraph":
                        txt = extract_inline(sub.get("inlineContent"), refs).strip()
                        if txt:
                            prefix = f"{indent}- " if first else f"{indent}  "
                            out.append(f"{prefix}{txt}")
                            first = False
                    else:
                        nested: list[str] = []
                        render_blocks([sub], refs, nested, indent=indent + "  ")
                        out.extend(line for line in nested if line != "")
            out.append("")
        elif kind == "orderedList":
            for idx, item in enumerate(block.get("items", []), start=1):
                content = item.get("content", [])
                first = True
                for sub in content:
                    if sub.get("type") == "paragraph":
                        txt = extract_inline(sub.get("inlineContent"), refs).strip()
                        if txt:
                            prefix = f"{indent}{idx}. " if first else f"{indent}   "
                            out.append(f"{prefix}{txt}")
                            first = False
                    else:
                        nested = []
                        render_blocks([sub], refs, nested, indent=indent + "   ")
                        out.extend(line for line in nested if line != "")
            out.append("")
        elif kind == "aside":
            style = block.get("name") or block.get("style", "Note").capitalize()
            inner: list[str] = []
            render_blocks(block.get("content", []), refs, inner)
            out.append(f"{indent}> **{style}**")
            for line in inner:
                if line:
                    out.append(f"{indent}> {line}")
                else:
                    out.append(f"{indent}>")
            out.append("")
        elif kind == "table":
            rows = block.get("rows", [])
            if not rows:
                continue
            header_mode = block.get("header", "none")
            rendered_rows: list[list[str]] = []
            for row in rows:
                cells: list[str] = []
                for cell in row:
                    cell_lines: list[str] = []
                    render_blocks(cell, refs, cell_lines)
                    cell_text = " ".join(l.strip() for l in cell_lines if l.strip()).replace("|", "\\|")
                    cells.append(cell_text)
                rendered_rows.append(cells)
            if not rendered_rows:
                continue
            cols = max(len(r) for r in rendered_rows)
            for r in rendered_rows:
                while len(r) < cols:
                    r.append("")
            if header_mode == "row" and len(rendered_rows) >= 1:
                out.append("| " + " | ".join(rendered_rows[0]) + " |")
                out.append("| " + " | ".join(["---"] * cols) + " |")
                for r in rendered_rows[1:]:
                    out.append("| " + " | ".join(r) + " |")
            else:
                out.append("| " + " | ".join([""] * cols) + " |")
                out.append("| " + " | ".join(["---"] * cols) + " |")
                for r in rendered_rows:
                    out.append("| " + " | ".join(r) + " |")
            out.append("")
        elif kind == "termList":
            for item in block.get("items", []):
                term = extract_inline(item.get("term", {}).get("inlineContent"), refs).strip()
                def_blocks = item.get("definition", {}).get("content", [])
                def_lines: list[str] = []
                render_blocks(def_blocks, refs, def_lines)
                def_text = " ".join(l.strip() for l in def_lines if l.strip())
                if term or def_text:
                    out.append(f"{indent}- **{term}**: {def_text}")
            out.append("")
        elif kind == "content":
            render_blocks(block.get("content", []), refs, out, indent=indent)


def fetch_chapter(slug: str, fetched_date: str) -> tuple[str, str, int]:
    url = f"{API_BASE}/{slug}.json"
    req = urllib.request.Request(url, headers={"User-Agent": "Playfolio-HIG-Sync/1.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        data = json.loads(resp.read().decode("utf-8"))

    title = data.get("metadata", {}).get("title", slug)
    refs = data.get("references", {})
    abstract_text = extract_inline(data.get("abstract"), refs).strip()
    source_url = f"{WEB_BASE}/{slug}"

    lines: list[str] = [
        f"# {title}",
        "",
        f"> Source: {source_url}  ",
        f"> Synced: {fetched_date}",
        "",
    ]
    if abstract_text:
        lines.extend([abstract_text, ""])

    for section in data.get("primaryContentSections", []):
        if section.get("kind") == "content":
            render_blocks(section.get("content", []), refs, lines)

    md = "\n".join(lines).strip() + "\n"
    target = OUT_DIR / f"{slug}.md"
    target.write_text(md, encoding="utf-8")
    return title, target.name, len(md.encode("utf-8"))


def write_index(results: dict[str, tuple[str, str, int]], fetched_date: str) -> None:
    lines: list[str] = [
        "# Apple Human Interface Guidelines — Local macOS Reference",
        "",
        f"Synced from Apple's official HIG JSON endpoint (`{API_BASE}/<slug>.json`) on **{fetched_date}** via [`scripts/sync-apple-hig.py`](../../scripts/sync-apple-hig.py).",
        "",
        "## Playfolio Quick Lookup (Read Before Editing UI/Icons)",
        "",
        "| When modifying... | Read these chapters first |",
        "| --- | --- |",
    ]
    for topic, docs in QUICK_LOOKUP:
        linked = ", ".join(f"[{d.strip()}]({d.strip()})" for d in docs.split(","))
        lines.append(f"| {topic} | {linked} |")
    lines.append("")

    for group_name, slugs in CHAPTER_GROUPS:
        lines.append(f"## {group_name}")
        lines.append("")
        for slug in slugs:
            if slug in results:
                title, filename, size = results[slug]
                kb = size / 1024.0
                lines.append(f"- [{title}]({filename}) (`{kb:.1f} KB`) — [Apple Docs]({WEB_BASE}/{slug})")
            else:
                lines.append(f"- `{slug}` (failed to fetch)")
        lines.append("")

    index_path = OUT_DIR / "INDEX.md"
    index_path.write_text("\n".join(lines), encoding="utf-8")


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    fetched_date = dt.date.today().isoformat()
    results: dict[str, tuple[str, str, int]] = {}
    failures: list[tuple[str, str]] = []

    all_slugs = [s for _, group in CHAPTER_GROUPS for s in group]
    for slug in all_slugs:
        try:
            title, filename, size = fetch_chapter(slug, fetched_date)
            results[slug] = (title, filename, size)
            print(f"OK   {slug:24s} -> {filename} ({size/1024:.1f} KB)")
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError) as exc:
            failures.append((slug, str(exc)))
            print(f"FAIL {slug:24s} -> {exc}", file=sys.stderr)

    write_index(results, fetched_date)
    total_kb = sum(v[2] for v in results.values()) / 1024.0
    print(f"\nSynced {len(results)}/{len(all_slugs)} chapters ({total_kb:.1f} KB) into {OUT_DIR}")
    if failures:
        print(f"Failures: {failures}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
