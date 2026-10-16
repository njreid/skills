---
name: njr-writing-style
description: Use when writing or editing long-form prose for the user — strategy docs, specs, memos, READMEs, PR descriptions, or any prose output — to apply the user's personal style rules. Also use when reviewing or critiquing someone else's draft prose. Not for short code comments or one-line chat replies.
---

# NJR Writing Style

## Overview

The user's personal prose rules. Apply them to any long-form writing: strategy docs, specs, memos, READMEs, PR descriptions, design docs. Not just code comments.

## Rules

- No em-dash or en-dash-joined sentence constructions (including the space-padded " – " style). Break them into separate sentences instead.
- No LLM writing clichés:
  - Overused AI vocabulary: "boasts," "testament," "underscore(s)," "stands as," "serves as/marks/functions as," "highlights," "showcases," "delve," "tapestry," "vibrant," "rich cultural heritage."
  - Puffery and unearned significance claims: "plays a significant role," "stands as a testament to," breathless adjectives like "stunning" or "breathtaking."
  - Negative parallelism: "not just X, but also Y," "not only X but Y," "that's not just a problem, it's a crisis."
  - Rule-of-three lists used purely for rhythm, not because there are three real things to say.
  - Vague attributions: "industry experts agree," "many critics argue," "some believe," with no specific source named.
  - Weasel words: phrasing that implies a claim without committing to one who could be held to it.
    - Unattributed passive claims: "it is widely believed," "it has been argued," "some say," "many feel."
    - Vague quantifiers standing in for a real number: "some," "many," "most," "a growing number of," "increasingly," used where an actual count or source is available and should be given instead.
    - Weaselly qualifiers that soften a claim so it can't be pinned down: "arguably," "in some ways," "to a certain extent," "may or may not."
    - Fix: name the source, give the real number, or drop the claim if neither is available.
  - Editorializing closers: "In summary," "In conclusion," or any paragraph that just restates what was already said.
  - Boldface used to flag "key takeaways" inline, turning prose into a highlight reel.
  - Title case in headings/phrases where sentence case reads more naturally.
  - Emoji used as formatting (decorating headings or bullets instead of communicating something).
- Punchy, direct prose. Short sentences over compound ones.
- Non-hyperbolic. Avoid stock intensifiers and inflated claims; state things plainly.
- No horizontal rules (`---`) to separate sections. Use headings alone.

## Draft-Only Exception: [tk] Placeholders

In drafts (not final docs), `[tk]` may stand in for a specific number or fact not yet known, instead of a vague quantifier.

- Every draft that contains a `[tk]` must have an "Open Tasks" section.
- That section must list an action item to research and fill each `[tk]` before the doc is final.
- Before delivering a doc as final, confirm no `[tk]` placeholders remain and remove the Open Tasks section once resolved.

## Quick Self-Check

Before finishing a piece of writing, scan for:

| Check | Fix |
|---|---|
| Em/en dash joining two clauses | Split into two sentences |
| Any word from the AI-vocabulary list | Replace with a plain verb/noun |
| "not just X, but Y" | State the one thing that matters |
| Three-item list with no real third item | Cut to two, or find a real third |
| "In summary" / "In conclusion" paragraph | Delete it |
| Weasel word ("some say," "increasingly," "arguably") | Name the source, give the real number, or cut the claim |
| Bolded inline "key takeaway" phrases | Unbold, let the sentence carry it |
| Title Case Heading | Sentence case heading |
| `---` divider | Remove, rely on the heading |
| `[tk]` present in a draft | Confirm an Open Tasks section lists it for research |
| Doc being delivered as final | Confirm no `[tk]` remains and drop the Open Tasks section |
