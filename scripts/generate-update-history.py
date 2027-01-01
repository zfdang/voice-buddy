"""Convert published GitHub releases to plain-text notes for the About pane."""
import html
import json
import re
import sys
from pathlib import Path


def notes(body, highlights):
    for line in (body or "").splitlines():
        if line.strip() in ("---", "<details>") or line.startswith("## New Contributors"):
            break
        if not line.startswith(("- ", "* ")):
            continue
        raw = line[2:].strip()
        gh_pr = re.search(r" by @\S+ in https://github\.com/[^/\s]+/[^/\s]+/pull/(\d+)$", raw)
        text = re.sub(r" by @\S+ in https://.*$", "", raw).strip()
        if text.startswith(("**Commit**", "**Build**", "**Download**")):
            continue
        pr = re.search(r"\((#\d+)\)$", text)
        pr_key = pr[1] if pr else (f"#{gh_pr[1]}" if gh_pr else None)
        if pr_key and pr_key in highlights:
            yield highlights[pr_key]
        elif text:
            text = re.sub(r"^\*\*[^*]+\*\*:\s*", "", text)
            text = re.sub(r"\\([\[\]])", r"\1", html.unescape(text))
            yield [text, text]


def history(rows, highlights):
    for tag, published, body in rows:
        if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag) or not published:
            continue
        pairs = highlights.get(tag) or list(notes(body, highlights))
        yield dict(version=tag[1:], date=published[:10],
                   en=[en for en, zh in pairs], zh=[zh for en, zh in pairs])


if __name__ == "__main__":
    highlights = json.loads(Path(__file__).with_name("update-highlights.json").read_text())
    releases = list(history(map(json.loads, sys.stdin), highlights))
    if not releases:
        sys.exit("No published releases found")
    json.dump(releases, sys.stdout, ensure_ascii=False, indent=2)
