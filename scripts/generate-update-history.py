"""Convert published GitHub releases to plain-text notes for the About pane."""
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
        text = re.sub(r" by @\S+ in https://.*$", "", line[2:]).strip()
        if text.startswith(("**Commit**", "**Build**", "**Download**")):
            continue
        pr = re.search(r"\((#\d+)\)$", text)
        if pr and pr[1] in highlights:
            yield highlights[pr[1]]
        elif text:
            text = re.sub(r"^\*\*[^*]+\*\*:\s*", "", text)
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
