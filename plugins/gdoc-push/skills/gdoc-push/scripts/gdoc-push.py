#!/usr/bin/env python3
"""Push a Markdown file to a Google Doc, converted server-side by Drive.

The Doc ID lives in the Markdown file's own front matter under `gdoc-id`. When
it is there, this replaces that Doc's content in place, so the link stays stable
across re-pushes. When it is absent, this creates a Doc and writes the new ID
back into the front matter, adding a front matter block if the file has none.

Comments on a replaced Doc survive. Anchored suggestions may not.

Uses the gcloud user credential already on this machine, which needs Drive
scope. If it does not have it:

    gcloud auth login --enable-gdrive-access

Usage:
    scripts/gdoc-push.py <file.md> [--title TITLE] [--folder FOLDER_ID]
                                   [--doc-id DOC_ID] [--new] [--dry-run]

Stdlib only.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid

DOC_MIME = "application/vnd.google-apps.document"
UPLOAD = "https://www.googleapis.com/upload/drive/v3/files"
FIELDS = "fields=id,name,webViewLink"
ID_KEY = "gdoc-id"
# The body group is optional so an empty block (`---` immediately followed by
# `---`) still counts as front matter rather than leaking its fences into the
# document body. Keeping the newline inside the group means a bare `foo---` line
# is not mistaken for the closing fence.
FM_RE = re.compile(r"\A---\r?\n(?:(?P<body>.*?)\r?\n)?---[ \t]*\r?\n?", re.DOTALL)


def access_token() -> str:
    try:
        out = subprocess.run(
            ["gcloud", "auth", "print-access-token"],
            capture_output=True,
            text=True,
            check=True,
        )
    except (OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"could not get a gcloud access token: {exc}")
    token = out.stdout.strip()
    if not token:
        sys.exit("gcloud returned an empty access token; run 'gcloud auth login --enable-gdrive-access'")
    return token


def split_front_matter(text: str) -> tuple[dict[str, str], str]:
    """Return the leading front matter as a dict, and the text after it."""
    match = FM_RE.match(text)
    if not match:
        return {}, text
    meta: dict[str, str] = {}
    for line in (match.group("body") or "").splitlines():
        key, sep, value = line.partition(":")
        if sep:
            meta[key.strip().lower()] = value.strip()
    return meta, text[match.end():]


def write_doc_id(path: pathlib.Path, doc_id: str) -> None:
    """Record doc_id in the file's front matter, creating the block if needed."""
    text = path.read_text(encoding="utf-8")
    match = FM_RE.match(text)
    if match:
        block = match.group("body") or ""
        line = f"{ID_KEY}: {doc_id}"
        if re.search(rf"^{re.escape(ID_KEY)}\s*:", block, re.MULTILINE):
            block = re.sub(rf"^{re.escape(ID_KEY)}\s*:.*$", line, block, count=1, flags=re.MULTILINE)
        elif not block.strip():
            block = line
        else:
            block = block.rstrip("\n") + "\n" + line
        text = f"---\n{block}\n---\n" + text[match.end():]
    else:
        text = f"---\n{ID_KEY}: {doc_id}\n---\n\n" + text
    path.write_text(text, encoding="utf-8")


def title_from(body: str, fallback: str) -> str:
    for line in body.splitlines():
        if line.startswith("# "):
            return line[2:].strip().replace("`", "")
    return fallback


def multipart(meta: dict, body: bytes) -> tuple[str, bytes]:
    boundary = "b" + uuid.uuid4().hex
    payload = (
        f"--{boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".encode()
        + json.dumps(meta).encode()
        + f"\r\n--{boundary}\r\nContent-Type: text/markdown; charset=UTF-8\r\n\r\n".encode()
        + body
        + f"\r\n--{boundary}--\r\n".encode()
    )
    return boundary, payload


def send(url: str, method: str, token: str, content_type: str, payload: bytes) -> dict:
    req = urllib.request.Request(
        url,
        data=payload,
        method=method,
        headers={"Authorization": "Bearer " + token, "Content-Type": content_type},
    )
    try:
        with urllib.request.urlopen(req) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode(errors="replace")[:600]
        sys.exit(f"Drive API returned {exc.code}:\n{detail}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("markdown", type=pathlib.Path)
    ap.add_argument("--title", help="Doc title. Defaults to front matter 'title', else the first level-1 heading, else the filename.")
    ap.add_argument("--folder", help="Drive folder ID to create the Doc in. Only used when creating.")
    ap.add_argument("--doc-id", help="Replace this Doc, overriding the front matter's gdoc-id.")
    ap.add_argument("--new", action="store_true", help="Create a new Doc even if the front matter names one.")
    ap.add_argument("--dry-run", action="store_true", help="Report what would happen and exit without calling Drive.")
    args = ap.parse_args(argv)

    if not args.markdown.exists():
        sys.exit(f"no such file: {args.markdown}")
    meta, content = split_front_matter(args.markdown.read_text(encoding="utf-8"))
    body = content.encode("utf-8")

    doc_id = None if args.new else (args.doc_id or meta.get(ID_KEY) or None)
    title = args.title or meta.get("title") or title_from(content, args.markdown.stem)

    if args.dry_run:
        action = f"replace Doc {doc_id}" if doc_id else "create a new Doc"
        print(f"would {action} titled {title!r} from {len(body)} bytes of markdown")
        return 0

    token = access_token()

    if doc_id:
        url = f"{UPLOAD}/{doc_id}?uploadType=media&{FIELDS}"
        out = send(url, "PATCH", token, "text/markdown; charset=UTF-8", body)
        print(f"replaced: {out['name']}")
    else:
        create: dict = {"name": title, "mimeType": DOC_MIME}
        if args.folder:
            create["parents"] = [args.folder]
        boundary, payload = multipart(create, body)
        url = f"{UPLOAD}?uploadType=multipart&{FIELDS}"
        out = send(url, "POST", token, f"multipart/related; boundary={boundary}", payload)
        write_doc_id(args.markdown, out["id"])
        print(f"created:  {out['name']}")
        print(f"recorded {ID_KEY}: {out['id']} in {args.markdown}")

    print(f"link:     {out['webViewLink']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
