---
name: datastar-rust-axum-maud
description: Use when building or modifying a web app on the Rust + Axum + Maud + Datastar + PicoCSS stack — view templates, live validation, SSE streams, vendored assets, Cedar/CEL authorization. Captures the structural patterns and the gotchas that bite if you don't know them.
---

# Datastar + Rust + Axum + Maud

Use this skill for server-rendered Rust web apps built from Axum handlers, Maud templates, Datastar signals/SSE, and small vanilla-JS enhancements. Prefer Maud functions for mostly stateless UI; use custom elements only when browser-local state or rendering logic is substantial.

## First Moves

1. Identify the exact stack versions from `Cargo.toml` and vendored `static/datastar.min.js`.
2. Inspect existing template, handler, CSS, and Datastar helper patterns before adding new ones.
3. Keep state-changing commands server-authoritative. Datastar signals are UI input, not security.
4. For UI fixes, verify in a browser: console, network payloads, DOM patch targets, and responsive breakpoints.

## Reference Map

Read only the reference needed for the task:

- `references/datastar-v1.md`: Datastar v1 signal syntax, request shapes, SSE patch helpers, duplicate-id patch target hygiene, migration and debugging.
- `references/maud-ui.md`: Maud syntax gotchas, layout/templates, static assets, theming, web components, and Justfile/runtime CWD traps.
- `references/axum-state-streams.md`: Axum routing/extractors, AppState, event log stores, broadcast SSE, and a minimum viable app skeleton.
- `references/cedar-cel.md`: Cedar/CEL integration, permission hints, server rechecks, and validation ordering.

## Critical Gotchas

- Maud: avoid `tag#id` shorthand for tags like `input#x`; use `input.class id="x"`.
- Datastar v1: use quoted colon attributes in Maud, e.g. `"data-bind:q"` and `"data-on:input"`.
- Datastar v1 GET sends one `?datastar=<json>` envelope, not flat query params.
- Datastar v1 POST/PUT/PATCH/DELETE sends JSON signal store bodies, not form bodies.
- One-shot Datastar patches should usually be static `text/event-stream` responses, not one-shot `Sse::new`.
- Strip newlines before putting Maud HTML into a single SSE `data: elements ...` line.
- Every patch target `id` must be globally unique, including hidden mobile/desktop variants.
- Use delegated JS for controls inside Datastar-patched regions; direct listeners are lost after replacement.
- Vendor runtime JS/CSS/fonts for deployable apps; runtime CDN is a bug unless explicitly a throwaway prototype.
- Re-run authz/validation on inbound commands. UI permission masks are hints only.

## Common Debug Checklist

- No network request: check `data-on:*` spelling and whether the control has the needed `data-bind`.
- Request body/query empty: confirm Datastar version and decode the v1 envelope/body shape.
- SSE arrives but no DOM update: check event name (`datastar-patch-elements`), `data: elements`, selector/id, and raw newlines.
- Wrong responsive copy updates: check duplicate IDs and patch both mobile/desktop targets explicitly.
- Button works before a patch but not after: move the listener to delegated JS on `document` or a stable parent.
- Axum route misses after upgrade: 0.7 uses `:id`; 0.8 uses `{id}`.
- Relative data/static paths fail under `just`: `cargo run --manifest-path` does not change CWD; `cd` first.

## Default Patterns

Use a tiny local Datastar bridge unless the repo already has a good helper:

- `parse_signals_get(&HashMap<String, String>) -> serde_json::Value`
- `sse_patch_elements(markup, selector, mode) -> Response`

Use Maud for components:

```rust
pub fn component(id: &str, active: bool) -> Markup {
    html! {
        section id=(id) data-active=(active.to_string()) {
            /* escaped by default */
        }
    }
}
```

Use delegated JS for patched controls:

```js
document.addEventListener('click', (e) => {
  const button = e.target.closest?.('[data-action="toggle"]');
  if (!button) return;
  document.body.classList.toggle('is-open');
});
```

## Final Principles

1. Server is truth.
2. Maud over string-built HTML.
3. Pin Datastar end-to-end: bundle, attributes, request shape, and SSE vocabulary.
4. Patch by stable, unique DOM boundaries.
5. Small vanilla JS is fine for browser-local interaction; no framework needed.
