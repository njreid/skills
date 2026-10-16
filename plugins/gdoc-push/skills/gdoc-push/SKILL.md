---
name: gdoc-push
description: Use when the user asks to push, publish, or sync a Markdown file to a Google Doc. Uploads the file to Drive, which converts it to a Doc. The Doc ID round-trips through the Markdown file's own YAML front matter under `gdoc-id`, so the first push creates a Doc and records its ID, and every later push replaces that same Doc in place and the link stays stable.
---

# gdoc-push

## how to run it

```
python3 ~/.claude/skills/gdoc-push/scripts/gdoc-push.py <file.md>
```

Flags:

- `--title TITLE` sets the Doc title. Otherwise it uses front matter `title`, then the first level-1 heading, then the filename.
- `--folder FOLDER_ID` picks the Drive folder. Only applies when creating.
- `--doc-id DOC_ID` replaces that Doc, overriding the front matter.
- `--new` forces a new Doc even when the front matter names one.
- `--dry-run` prints the action it would take and exits without calling Drive. Use it to confirm you are about to replace the right Doc.

## create vs replace

The script reads the front matter first. If `gdoc-id` is there, it PATCHes that Doc, replacing its content. If it is missing, it creates a Doc and writes the new ID back into the front matter, adding a front matter block if the file had none. Front matter is stripped before upload, so it never shows up in the Doc.

Replacing keeps existing comments on the Doc. Anchored suggestions may not survive.

## prerequisite

Auth comes from the gcloud user credential on this machine, which needs Drive scope. If the push fails on auth:

```
gcloud auth login --enable-gdrive-access
```
