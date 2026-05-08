---
name: datastar-rust-axum-maud
description: Use when building or modifying a web app on the Rust + Axum + Maud + Datastar + PicoCSS stack — view templates, live validation, SSE streams, vendored assets, Cedar/CEL authorization. Captures the structural patterns and the gotchas that bite if you don't know them.
---

# Datastar + Rust + Axum + Maud — stack reference

The stack: **Axum** (HTTP), **Maud** (typed HTML templates), **Datastar** (signals + SSE on the wire — *no* JS framework on the client), **PicoCSS** (semantic dark-mode-friendly defaults), optionally **Cedar** (authz) and **CEL** (validation/policy expressions).

This skill exists because every layer has subtle traps that don't show up until runtime. Read top-to-bottom before your first MVP; thereafter use as a lookup.

---

## 1. Project layout that works

```
my-app/
├── Cargo.toml
├── kdl/                  # schemas, policies — anything that's data, not code
├── policies/             # *.cedar
├── static/               # vendored JS, fonts, hljs themes — never load from CDN at runtime
│   ├── datastar.min.js
│   └── fonts/
├── data/                 # runtime event log / sqlite — gitignored
└── src/
    ├── main.rs           # router + AppState + spawn background tasks
    ├── views.rs          # Maud templates (one fn per page or component)
    ├── handlers.rs       # thin Axum handlers; one per route
    ├── store.rs          # event log + projections + broadcast channel
    ├── auth.rs           # Cedar wrapper, principal/permission helpers
    ├── cel_eval.rs       # CEL evaluator + check-block runner
    └── seed.rs           # initial fixtures
```

Run from inside the project dir so relative paths (`kdl/`, `policies/`, `static/`, `data/`) resolve. **Justfile recipes that run the binary must `cd` first** (see §9).

---

## 2. Maud — what works, what bites

### 2.1 Layout fn pattern

Every page goes through a shared `layout(...)` fn that returns `Markup`. Body content is also `Markup`. Compose by passing markup into markup.

```rust
use maud::{html, Markup, PreEscaped, DOCTYPE};

pub fn layout(title: &str, body: Markup) -> Markup {
    html! {
        (DOCTYPE)
        html lang="en" data-theme="dark" {
            head {
                meta charset="utf-8";
                title { (title) " — myapp" }
                link rel="stylesheet" href="/static/pico.min.css";
                script type="module" src="/static/datastar.min.js" {}
                style { (PreEscaped(STYLES)) }
            }
            body { main.container { (body) } }
        }
    }
}
```

### 2.2 Tag shorthand: the Rust 2021 prefix trap ⚠

`tag#id.class` shorthand looks elegant but **breaks for some tag names** under Rust 2021's reserved-prefix rule. `input#foo` and `div#bar` parse as "prefix `input` is unknown" — not a Maud bug, a tokenizer collision.

**Don't:**
```rust
input#global-search.search-input type="text";    // error
div#search-results.search-dropdown {}             // error
```

**Do:**
```rust
input.search-input id="global-search" type="text";
div.search-dropdown id="search-results" {}
```

Class-only shorthand (`div.foo.bar`) is fine. Stack class shorthand first, then `id=` as a regular attribute.

### 2.3 Hyphenated tags (custom elements)

Hyphens aren't valid Rust idents, so `<schema-block>` can't be a Maud tag. Wrap in `PreEscaped` to inject literal HTML around interpolated content:

```rust
(PreEscaped(r#"<schema-block lang="kdl">"#))
(src)                           // auto-escapes — safe
(PreEscaped("</schema-block>"))
```

`(src)` HTML-escapes by default. Use `(PreEscaped(s))` only for raw HTML you control.

### 2.4 Conditional classes

```rust
class={ @if active { "tab on" } @else { "tab off" } }
```

Or with a let:
```rust
@let cls = if active { "on" } else { "off" };
span class={ "tab " (cls) } { "Hello" }
```

### 2.5 Repeating + early return inside a template

```rust
@for item in items { (row(item)) }

@if items.is_empty() {
    p { em { "No records." } }
} @else {
    table { /* ... */ }
}
```

### 2.6 Custom string-typed attributes

For `data-bind=(field_name)` where `field_name` is a `&str`, Maud will quote and escape automatically. Don't write `data-bind="(field_name)"` — that's a literal `"(field_name)"` string.

### 2.7 Path interpolation

```rust
a href={ "/d/" (domain) "/" (component.name) "/" (record.id) } { "Open" }
form action={ "/login-as/" (user_id) } method="post" { /* ... */ }
```

The braces let you build a string from multiple pieces. Each `(x)` call uses `Display`.

---

## 3. Datastar — signals and SSE

### 3.1 The single most important rule ⚠

**An input without `data-bind` does not publish its value to a signal.** When you fire `@post('/x')` from `data-on-input`, Datastar serializes the *current signals object* — not the input's value. With no binding, body is `{}` and the server reads `value=""`.

**Always pair `data-on-input` with `data-bind`:**

```rust
input type="text" name="title"
    data-bind=(field_name)                       // creates signal `title`
    data-on-input=(format!("@post('{}')", url)); // sends signals JSON body
```

Symptom of forgetting this: live validation always reports the empty-string outcome (e.g. `Failed: size(value) > 5` even when you've typed paragraphs). Look at the request body in DevTools to confirm.

### 3.2 Signal binding forms — **colon syntax is mandatory in v1.0.x** ⚠

Datastar v1's plugin parser splits attribute names at `:` to extract the plugin argument. **Kebab-form `data-bind-FOO` is NOT a binding in v1** — it's a custom attribute the runtime silently ignores. The same applies to event handlers (`data-on-…`).

Two forms work:

- **`data-bind:FOO`** (colon shorthand, no attribute value). Plugin = `bind`, argument = `FOO`. The form the v1 reference HTML uses.
- **`data-bind="FOO"`** (explicit value form). Plugin = `bind`, argument supplied via the value. Useful when the signal name is dynamic.

The kebab form `data-bind-FOO` is **silently inert** in v1.0.x. No console error. The input simply isn't bound, so `@get`/`@post` on the same element fire with empty signals (or don't fire at all).

⚠ **Maud requires quoting the attribute name** for colons because `:` isn't a Rust identifier character:

```rust
input.search-input
    "data-bind:q"                                 // empty-value form
    "data-on:input"="@get('/search')";
```

For dynamic names use the value form instead — no quoting needed:

```rust
input
    data-bind=(f.name)                            // dynamic signal name
    "data-on:input"=(format!("@post('{}')", url));
```

If you migrate from beta.11 (where kebab worked), every `data-bind-X` and `data-on-Y` attribute needs to flip to colon. Symptom of missing one: that input/control silently does nothing — no network request, no console message.

### 3.3 Request shapes — read this once carefully ⚠

**The shape changed between Datastar versions.** Pin a known-good combo and don't drift.

#### Datastar v1.0.x (current, recommended)

| Datastar action | Wire format |
|---|---|
| `@get('/x')` | GET with signals as a single envelope query param: `?datastar=<urlencoded JSON of all signals>`. The server sees one query key called `datastar` whose value is a JSON object. |
| `@post('/x')` | POST with **JSON body** containing the entire signal store. `Content-Type: application/json`. |
| `@put`, `@patch`, `@delete` | Same JSON-body shape as POST. |

Server-side decoders:

```rust
// GET — read the envelope key, parse, pluck what you need
pub async fn search(
    Query(params): Query<HashMap<String, String>>,
    State(state): State<AppState>,
) -> Response {
    let q = params.get("datastar")
        .and_then(|env| serde_json::from_str::<serde_json::Value>(env).ok())
        .and_then(|v| v.get("q").and_then(|q| q.as_str().map(str::to_string)))
        .unwrap_or_default();
    /* … */
}

// POST — body IS the signal store (flat JSON)
pub async fn draft_save(
    State(state): State<AppState>,
    body: axum::Json<serde_json::Map<String, serde_json::Value>>,
) -> Response {
    let mut form: HashMap<String, String> = body.0.into_iter()
        .filter_map(|(k, v)| match v {
            serde_json::Value::String(s) => Some((k, s)),
            serde_json::Value::Number(n) => Some((k, n.to_string())),
            serde_json::Value::Bool(b)   => Some((k, b.to_string())),
            serde_json::Value::Null      => None,
            other                        => Some((k, other.to_string())),
        })
        .collect();
    /* … */
}
```

⚠ Common mistake: writing `Query<MySignals>` with field-by-field deserialization. v1 sends ONE query key (`datastar`), not flat keys. `Query<MySignals>` will silently see `params.q == None` for every request. The fix is to extract the envelope first.

#### Datastar v1.0.0-beta.11 (legacy)

Beta.11 sent flat query params for GET and form-encoded body for POST. If you're stuck on beta.11, use `Query<MyStruct>` and `Form<HashMap<String, String>>`. Do **not** assume that pattern works on v1.0.x — see the symptom in the bugs table.

### 3.3a SSE protocol delta (beta.11 → v1.0.x) ⚠

The SSE wire vocabulary was renamed across the v1 release. Match your server output to the client you've vendored.

| Concept | beta.11 | v1.0.x |
|---|---|---|
| Patch HTML event name | `datastar-merge-fragments` | `datastar-patch-elements` |
| Patch HTML data line | `data: fragments <html>` | `data: elements <html>` |
| Patch signals event | `datastar-merge-signals` | `datastar-patch-signals` |
| Patch signals data line | `data: signals {…}` | `data: signals {…}` (unchanged) |
| Mode directive | `data: mergeMode append` | `data: mode append` |
| Selector directive | `data: selector #x` | `data: selector #x` (unchanged) |
| Mode values | outer / inner / append / prepend / before / after / morph | outer / inner / append / prepend / before / after / upsertAttributes (morph dropped) |

If your server emits `merge-fragments` and the client is `1.0.1`, the SSE message arrives in the browser, the EventSource fires `onmessage`, and **nothing happens** — silently. No console error. The client only listens for the new event names.

### 3.4 SSE response format — Datastar v1.0.x

The server replies to a Datastar action with `text/event-stream`. Each event:

```
event: datastar-patch-elements
data: selector #target-id            ← optional; defaults to id-based match
data: mode append                     ← optional; outer|inner|append|prepend|before|after|upsertAttributes
data: elements <li>…</li>             ← required
                                      ← blank line terminates the event
```

In Rust — Content-Length-bounded one-shot:

```rust
let body = format!(
    "event: datastar-patch-elements\n\
     data: selector #ticket-comments\n\
     data: mode append\n\
     data: elements {}\n\n",
    fragment_html.replace('\n', " ")        // SSE has no multi-line data: bodies
);

(
    [(header::CONTENT_TYPE, "text/event-stream"),
     (header::CACHE_CONTROL, "no-cache")],
    body,
).into_response()
```

For one-shot patches (search, validation feedback), the static-string pattern is enough — no `axum::response::sse::Sse` needed. The browser's fetch-event-source consumer handles a Content-Length-bounded body fine. Use `Sse::new(...).keep_alive(...)` only for long-lived streams (§4).

### 3.4a Two-helper bridge (recommended over the Rust SDK)

The `datastar = "0.3.x"` Rust SDK exists but: (a) requires axum 0.8, (b) has subtle one-shot SSE failure modes (silent no-merge, ERR_INCOMPLETE_CHUNKED_ENCODING) when paired with v1.0.x clients. For most apps, two ~30-line helpers cover the surface area:

```rust
// engine/src/datastar.rs

use axum::http::header;
use axum::response::{IntoResponse, Response};
use maud::Markup;
use std::collections::HashMap;

/// Emit a `datastar-patch-elements` SSE event as a Content-Length-bounded
/// one-shot response. Selector is optional (inferred from id by default);
/// mode defaults to `outer` if None.
pub fn sse_patch_elements(
    elements: Markup,
    selector: Option<&str>,
    mode: Option<&str>,
) -> Response {
    let mut body = String::from("event: datastar-patch-elements\n");
    if let Some(s) = selector { body.push_str(&format!("data: selector {}\n", s)); }
    if let Some(m) = mode     { body.push_str(&format!("data: mode {}\n", m)); }
    body.push_str(&format!("data: elements {}\n\n",
        elements.into_string().replace('\n', " ")));
    (
        [(header::CONTENT_TYPE, "text/event-stream"),
         (header::CACHE_CONTROL, "no-cache")],
        body,
    ).into_response()
}

/// Decode the Datastar v1 signal envelope from a GET request.
/// Returns the parsed JSON object, or an empty map if absent/malformed.
pub fn parse_signals_get(query: &HashMap<String, String>) -> serde_json::Value {
    query.get("datastar")
        .and_then(|env| serde_json::from_str(env).ok())
        .unwrap_or(serde_json::Value::Object(serde_json::Map::new()))
}

/// For POST/PUT/PATCH/DELETE, the body IS the signal store. Use:
///   body: axum::Json<serde_json::Map<String, serde_json::Value>>
/// directly in the handler signature; coerce types as needed.
```

Handler use:

```rust
pub async fn search(
    Query(query): Query<HashMap<String, String>>,
    State(state): State<AppState>,
) -> Response {
    let signals = crate::datastar::parse_signals_get(&query);
    let q = signals.get("q").and_then(|v| v.as_str()).unwrap_or("");
    /* … run search … */
    crate::datastar::sse_patch_elements(views::search_results(q, &hits), None, None)
}
```

### 3.5 Always strip newlines from fragment HTML before splicing into `data:`

`data:` lines in SSE can't contain raw `\n`. Either replace newlines with spaces, or split into multiple `data:` lines (Datastar will concatenate). Easiest: `.replace('\n', " ")` — Maud-rendered HTML usually has newlines.

### 3.6 Datastar v1 modifier syntax — verify before using

Modifiers like debounce / throttle have specific syntax that's easy to mistype, and a *wrong* modifier silently disables the action. When in doubt:

1. Skip the modifier first (`data-on-input="@post(...)"`).
2. Verify base behaviour works.
3. Add modifiers only after consulting the Datastar version you've vendored.

A handler that's fast and idempotent doesn't really need debounce.

### 3.7 SSE on page load

To open a long-running stream the moment a page renders:

```rust
ul#ticket-comments
    data-on-load=(format!("@get('/d/{}/{}/{}/stream')", domain, comp, id))
{ /* server-side rendered initial state */ }
```

`@get` against an `text/event-stream` response keeps the connection open and processes events as they arrive. The connection stays open for the life of the page.

### 3.8 Things that don't fit Datastar — use vanilla JS

`/`-to-focus, click-outside-to-close, marker animations: a small `<script>` block in the layout is cleaner than fighting Datastar's expression language. Keep it under 30 lines, no build step.

```html
<script>
document.addEventListener('keydown', (e) => {
  const t = (document.activeElement?.tagName || '').toUpperCase();
  if (e.key === '/' && t !== 'INPUT' && t !== 'TEXTAREA' && t !== 'SELECT') {
    e.preventDefault();
    document.getElementById('global-search')?.focus();
  }
});
document.addEventListener('click', (e) => {
  document.querySelectorAll('details[open]').forEach(d => {
    if (!d.contains(e.target)) d.removeAttribute('open');
  });
});
</script>
```

`<details>` + `<summary>` is the cheapest dropdown that exists. CSS-style the marker away with `summary::-webkit-details-marker { display: none; }` and use a manual chevron span you rotate via `[open]`.

---

## 4. Axum — routing, state, streams

### 4.1 Route param syntax

Axum **0.7** uses `:param`. Axum **0.8** uses `{param}`. Pin your version and don't mix.

```rust
.route("/d/:domain/:component/:id", get(detail))           // 0.7
.route("/d/{domain}/{component}/{id}", get(detail))        // 0.8
```

### 4.2 Extractors — pick the right one

| Want | Use |
|---|---|
| URL path params | `Path<(String, String, Uuid)>` |
| Query string | `Query<MyQueryStruct>` |
| Form body (HTML form post) | `Form<HashMap<String, String>>` or `Form<MyStruct>` |
| JSON body | `Option<Json<Value>>` (tolerate empty), or `Json<MyStruct>` |
| State (your AppState) | `State<AppState>` |
| Raw headers | `HeaderMap` |

### 4.3 Cookies — keep it raw for MVP

For a login-as switch or session ID cookie, manual header read avoids a tower-cookies dep:

```rust
fn current_user_id(headers: &HeaderMap) -> Option<Uuid> {
    let v = headers.get("cookie")?.to_str().ok()?;
    for kv in v.split(';') {
        let kv = kv.trim();
        if let Some(s) = kv.strip_prefix("mvp_user=") { return Uuid::parse_str(s).ok(); }
    }
    None
}

// Setting:
([(header::SET_COOKIE, "mvp_user=<uuid>; Path=/; HttpOnly; SameSite=Lax")],
 Redirect::to("/")).into_response()
```

### 4.4 AppState — Arc-everything

```rust
#[derive(Clone)]
pub struct AppState {
    pub schema: Arc<Workspace>,
    pub store:  Arc<Store>,
    pub auth:   Arc<AuthEngine>,
}
```

Clone is cheap because each field is `Arc<T>`. Background tasks need `state.clone()`.

### 4.5 Background tasks

Spawn after `.with_state(...)` and before `axum::serve`:

```rust
let app = Router::new()
    /* … */
    .with_state(state.clone());                  // .clone() so we can move state below

tokio::spawn(async move { simulate(state).await; });

let listener = tokio::net::TcpListener::bind("0.0.0.0:7470").await?;
axum::serve(listener, app).await?;
```

Forgetting `.clone()` ⇒ `error[E0382]: borrow of moved value: state`.

### 4.6 Long-lived SSE streams

For "broadcast events to whoever's watching this resource":

```rust
use async_stream::stream;
use axum::response::sse::{Event, KeepAlive, Sse};
use std::time::Duration;

pub async fn ticket_stream(State(state): State<AppState>, Path(id): Path<Uuid>) -> impl IntoResponse {
    let store = state.store.clone();
    let id_str = id.to_string();

    let s = stream! {
        let mut rx = store.subscribe();        // tokio::sync::broadcast::Receiver
        loop {
            match rx.recv().await {
                Ok(evt) => {
                    if matches_filter(&evt, &id_str) {
                        let frag = render_fragment(&evt);
                        let payload = format!(
                            "selector #ticket-comments\nmode append\nelements {}",
                            frag.into_string().replace('\n', " ")
                        );
                        yield Ok::<_, std::convert::Infallible>(
                            Event::default().event("datastar-patch-elements").data(payload)
                        );
                    }
                }
                Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
            }
        }
    };

    Sse::new(s).keep_alive(KeepAlive::new().interval(Duration::from_secs(15)))
}
```

Four things that bite:
- The stream item type is `Result<Event, E>`; using `Infallible` keeps the bound trivial.
- `KeepAlive` matters — without it, NATs/proxies kill idle streams.
- The `axum::response::sse::Event::data(...)` value is a single string; multi-line `data:` is created by including `\n` in that string.
- ⚠ **One-shot `Sse::new` streams are flaky.** `Sse::new(stream! { yield once; })` (no infinite loop, no keep-alive) sometimes produces an `ERR_INCOMPLETE_CHUNKED_ENCODING` in Chrome — the final chunk terminator doesn't always flush. For non-streaming patches use the static-string `(headers, body).into_response()` pattern from §3.4 instead. Reserve `Sse::new` for actually-long-lived streams.

### 4.7 Returning HTML from a handler

Wrap maud `Markup` in `Html(...)` to set Content-Type:

```rust
Html(views::layout("title", body).into_string()).into_response()
```

---

## 5. Event-sourced store with broadcast

The pattern that powers the live UX: event log on disk, in-memory projection, broadcast channel for fan-out.

```rust
pub struct Store {
    log_path: PathBuf,
    inner: RwLock<Inner>,                                     // entities + events
    broadcast: tokio::sync::broadcast::Sender<Event>,
}

impl Store {
    pub fn open(path: PathBuf) -> Result<Self> {
        let mut inner = Inner::default();
        if path.exists() {
            for line in BufReader::new(File::open(&path)?).lines() {
                let evt: Event = serde_json::from_str(&line?)?;
                apply_event(&mut inner, &evt);
                inner.events.push(evt);
            }
        }
        let (tx, _) = tokio::sync::broadcast::channel(256);
        Ok(Self { log_path: path, inner: RwLock::new(inner), broadcast: tx })
    }

    pub fn subscribe(&self) -> broadcast::Receiver<Event> { self.broadcast.subscribe() }

    fn append<F: FnOnce(u64) -> Event>(&self, f: F) -> Result<Event> {
        let mut inner = self.inner.write();
        let seq = inner.next_seq; inner.next_seq += 1;
        let evt = f(seq);
        writeln!(OpenOptions::new().create(true).append(true).open(&self.log_path)?,
                 "{}", serde_json::to_string(&evt)?)?;
        apply_event(&mut inner, &evt);
        inner.events.push(evt.clone());
        drop(inner);                                          // release before broadcast
        let _ = self.broadcast.send(evt.clone());
        Ok(evt)
    }
}
```

Drop the lock *before* sending on the broadcast channel — receivers might call back into the store and deadlock otherwise.

A subscriber that lags will lose events; handle `RecvError::Lagged` by skipping and continuing (live UI is best-effort; durable state is the log).

---

## 6. Vendor everything, no CDN at runtime

For a docs site or a deployable app, fetch and bundle:

- **JS**: `datastar.min.js`, `highlight.min.js`, `mermaid.min.js`. Serve from `/static/`.
- **CSS**: PicoCSS or any theme.
- **Fonts**: woff2 files, latin-only subset is enough for most UIs.

### 6.1 At build time

Use `include_bytes!` / `include_str!` for static-site generators, and `nest_service("/static", ServeDir::new("static"))` at runtime for axum.

```rust
const DATASTAR_BUNDLE: &[u8] = include_bytes!("../assets/datastar.min.js");
const STYLE_CSS:       &str  = include_str!("../assets/style.css");
```

### 6.2 Fetching a Google Font

User-Agent matters — Google returns a different CSS based on it. Real Chrome UA gets you woff2 URLs:

```fish
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"
css=$(curl -sS -A "$UA" "https://fonts.googleapis.com/css2?family=Kanit:wght@700&display=swap")
url=$(echo "$css" | grep -oE 'https://[^)]+\.woff2' | tail -1)   # latin block is last
curl -fsSL "$url" -o assets/fonts/kanit-700.woff2
```

Reference locally:

```css
@font-face {
  font-family: "Kanit";
  font-style: normal;
  font-weight: 700;
  font-display: swap;
  src: url("/static/fonts/kanit-700.woff2") format("woff2");
}
```

---

## 7. Theming + forced dark

```rust
html lang="en" data-theme="dark" { /* … */ }
```

Pico picks this up. Layer your own CSS variables on top:

```css
[data-theme="dark"] {
  color-scheme: dark;
  --u-bg: #0b1020;
  --u-bg-elev: #111729;
  --u-bg-hover: #1a2238;
  --u-fg: #e5e7eb;
  --u-fg-muted: #9ca3af;
  --u-border: #1f2937;
  --u-accent: #60a5fa;
  --u-accent-strong: #2563eb;
}
```

Two recurring design patterns:

- **Sticky topnav**: `position: sticky; top: 0; z-index: 100; backdrop-filter: blur(8px);`
- **Fixed footer**: `position: fixed; bottom: 0; left: 0; right: 0; z-index: 50;` and **don't forget** `body { padding-bottom: <footer-height>; }` or the last paragraph hides under it.

---

## 8. Web components — minimum viable pattern

Custom elements in the browser are a clean fit for "render this code block / chart / diagram":

```html
<schema-block lang="kdl">domain "people" { … }</schema-block>
```

```js
class SchemaBlock extends HTMLElement {
  connectedCallback() {
    const lang = this.getAttribute('lang') || 'kdl';
    const code = this.textContent.replace(/^\n+/, '').replace(/\s+$/, '');
    const html = hljs.highlight(code, { language: lang, ignoreIllegals: true }).value;
    this.innerHTML = '<pre class="hljs"><code class="language-' + lang + '">' + html + '</code></pre>';
  }
}
if (!customElements.get('schema-block')) {
  customElements.define('schema-block', SchemaBlock);
}
```

CSS for the pre-JS state (so users see formatted text instantly, not blob):

```css
schema-block {
  display: block;
  white-space: pre;
  font-family: ui-monospace, monospace;
}
```

In Maud:

```rust
(PreEscaped(r#"<schema-block lang="kdl">"#))
(src)
(PreEscaped("</schema-block>"))
```

`(src)` HTML-escapes; `connectedCallback` reads `textContent` which un-escapes. Round-trip is correct.

---

## 9. Justfile for this stack

```just
set shell := ["bash", "-cu"]

default:
    @just --list

# `cargo run --manifest-path X` does NOT change CWD — the binary inherits the
# invoker's CWD. If you need relative paths to resolve from the project dir,
# `cd` before `cargo run`.
dev:
    cd app && cargo run

run:
    cd app && cargo run --release

build:
    cargo build --release --manifest-path app/Cargo.toml

check:
    cargo check --manifest-path app/Cargo.toml

clean:
    cargo clean --manifest-path app/Cargo.toml
    rm -rf app/data
```

The CWD trap is the single most common source of "works in cargo run but fails in `just dev`" bugs.

---

## 10. Cedar + CEL — light integration sketch

### 10.1 Cedar entities are rebuilt per request

For an MVP, just rebuild the `Entities` snapshot from the store on each request. Memoize once you have measurements:

```rust
pub fn build_entities(store: &Store) -> Result<Entities> {
    let mut entities = Vec::new();

    for d in &["eng", "people"] {
        let uid: EntityUid = format!("Domain::\"{}\"", d).parse()?;
        entities.push(CedarEntity::new(uid, HashMap::new(), HashSet::new())?);
    }
    // … users with parents from Membership entities
    // … resources with parents = Domain
    // … resources with attrs = ABAC fields (assignee, created_by)

    Entities::from_entities(entities, None).map_err(|e| anyhow!("{e}"))
}
```

### 10.2 Standard verb set

Six verbs covers most apps: **View, Read, Propose, Commit, Execute, Admin**. Map to Cedar `Action::"View"`, etc. Re-check on the server for every command.

### 10.3 Permission bitmask is a UI hint

Precompute the user's effective verbs per resource, push as a Datastar signal, and let the UI hide buttons accordingly — but **always re-run the Cedar check on the inbound command**. The signal is a latency win, not security.

### 10.4 CEL via cel-interpreter

```rust
use cel_interpreter::{Context, Program, Value as Cel};

fn run(expr: &str, value: &serde_json::Value) -> Result<bool> {
    let prog = Program::compile(expr).map_err(|e| anyhow!("compile: {e}"))?;
    let mut ctx = Context::default();
    bind_value(&mut ctx, "value", value);                  // string/int/float/bool
    let v = prog.execute(&ctx).map_err(|e| anyhow!("execute: {e}"))?;
    Ok(matches!(v, Cel::Bool(true)))
}
```

Coerce string-form numbers to numbers *before* binding when the field type is numeric:

```rust
let coerced = match (&field_type, &raw) {
    (FieldType::Int, Value::String(s)) => s.parse::<i64>().map(Value::from).unwrap_or(Value::Null),
    _ => raw,
};
```

A `check { case ... }` block returns the **first matching case**. Order from most-severe to least-severe (reject before warn) so the "right" message wins on overlapping conditions.

---

## 11. Common bugs and the fixes

| Symptom | Real cause | Fix |
|---|---|---|
| `Failed: <expr>` on every input change | Input has no `data-bind`; signal is empty | Add `data-bind=(field_name)` to the input |
| `prefix \`input\` is unknown` | Maud `tag#id` shorthand collides with Rust 2021 reserved prefix | Use `input.cls id="..."` |
| `Address already in use (os error 98)` | Stale process on the port | `pkill -f myapp; sleep 0.3` or `fuser -k 7470/tcp` |
| `Error: No such file or directory` from `just dev` | `cargo run --manifest-path` doesn't change CWD | `cd subdir && cargo run` in the recipe |
| Datastar SSE arrives but DOM doesn't update | Fragment HTML contained `\n`; SSE can't carry multi-line `data:` | `.replace('\n', " ")` on the fragment |
| Datastar SSE arrives, network shows 200, *still* no DOM update | Server emits `event: datastar-merge-fragments` but the vendored client is v1.0.x which only listens for `datastar-patch-elements` (silent — no console error) | Check `engine/static/datastar.min.js` banner for the version. Match the wire vocabulary (§3.3a) |
| Input fires no network requests on type; `@get` action seems dead | `data-bind-FOO` (kebab) is inert in v1.0.x — silently ignored. The input was never bound to a signal | Switch to colon form `"data-bind:foo"` (Maud-quoted). See §3.2 |
| `q=alice` returns "no matches" but Tantivy index is populated | Datastar v1 sends signals as `?datastar=<urlencoded JSON>` envelope, not flat `?q=alice`. `Query<MyStruct>` sees `q == None` for every request | Read `params["datastar"]`, parse JSON, pluck the field. See §3.3 |
| `/draft/save` 415 / 400 after Datastar upgrade | v1.0.x sends `Content-Type: application/json` for `@post`, beta.11 sent form-encoded | Replace `Form<HashMap<String, String>>` with `Json<serde_json::Map<String, Value>>` and coerce values |
| `ERR_INCOMPLETE_CHUNKED_ENCODING` on a Datastar-driven SSE response | One-shot `Sse::new(stream)` doesn't always flush the chunked-encoding terminator | Use the Content-Length-bounded static-string pattern from §3.4 for one-shots; reserve `Sse::new` for genuinely long-lived streams |
| Search/list shows "no matches" for the right user | Cookie identity is *another* user (shadow / next sibling) | Verify by reading the cookie or rendering current name; fix sed-pickers in tests |
| Cedar `Request::new` fails | Optional principal/action/resource changed across versions; signature mismatch | Read the rustdoc for your *exact* `cedar-policy` version; v4.x takes positional UIDs |
| KDL parse fails on `optional=true` | KDLv2 booleans are `#true` / `#false` / `#null` | Update KDL to use the `#` prefix |
| Background task panics at shutdown | Channel closed; `RecvError::Closed` | Match on the error and `break` cleanly |
| `cargo` rejects `datastar = "0.3.x"` | The Rust SDK requires `axum = "0.8"`; project on 0.7 | Upgrade axum (mechanical: `:id` → `{id}` in routes), then add the SDK. Or skip the SDK and use the two-helper bridge from §3.4a |
| Whole batch of `error: function takes 0 arguments but 1 was supplied` after axum upgrade | axum 0.8 path syntax is `{id}`, not `:id` | Sweep all `route("/x/:id", ...)` to `route("/x/{id}", ...)` |

---

## 12. End-to-end skeleton — minimum viable app

```rust
// src/main.rs
mod auth; mod handlers; mod store; mod views;

use axum::{routing::{get, post}, Router};
use std::sync::Arc;
use tower_http::services::ServeDir;

#[derive(Clone)]
pub struct AppState {
    pub store: Arc<store::Store>,
    pub auth:  Arc<auth::AuthEngine>,
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt::init();

    let store = store::Store::open("data/events.jsonl".into())?;
    let auth = auth::AuthEngine::load("policies/permissions.cedar")?;

    let state = AppState { store: Arc::new(store), auth: Arc::new(auth) };

    let app = Router::new()
        .route("/", get(handlers::home))
        .route("/d/:component/:id", get(handlers::detail))
        .route("/d/:component/:id/save", post(handlers::save))
        .route("/d/:component/:id/stream", get(handlers::stream))
        .route("/validate/:component/:field", post(handlers::validate))
        .nest_service("/static", ServeDir::new("static"))
        .with_state(state.clone());

    tokio::spawn(async move { background_task(state).await; });

    let listener = tokio::net::TcpListener::bind("127.0.0.1:7470").await?;
    axum::serve(listener, app).await?;
    Ok(())
}

async fn background_task(state: AppState) {
    loop {
        tokio::time::sleep(std::time::Duration::from_secs(10)).await;
        // emit events into store; broadcast fans them out to SSE subscribers
    }
}
```

Scale up from there: add the layout, paginated lists, edit forms with `data-bind` on every input, a `/stream` SSE per resource, and one `/validate` endpoint that runs the same CEL as the server-side commit path.

---

## 13. Final principles

1. **Server is truth.** Every UI hint is re-verified server-side. Datastar signals can be edited in DevTools.
2. **One vocabulary, two surfaces.** Validation, authorization, and command processing for live UI must use the *same* code path the actual commit uses. Otherwise drift.
3. **Vendor everything.** Runtime CDN is a bug. The JS/CSS/fonts are part of the deployment unit.
4. **Maud over format strings.** Compile-time HTML escaping prevents an entire vulnerability class. Reach for `PreEscaped` only when you must.
5. **Event log is canonical.** Projections, search indexes, broadcast streams — all are derived. If you're tempted to mutate state outside the log, take a walk and reconsider.
6. **Pin the Datastar version end-to-end.** The vendored `datastar.min.js`, the wire vocabulary (`patch-elements` vs `merge-fragments`), the request envelope (`?datastar=<json>` vs flat params), and any helper code you write must agree. Mismatches are silent.
7. **Two helpers beat the SDK.** A 30-line `sse_patch_elements(...)` and a 5-line `parse_signals_get(...)` cover ~95% of the surface area, ship today, and never have a version-skew problem with `axum`. The Rust SDK is a fine choice when stability lands; today you'll save hours by hand-rolling.

---

## 14. Datastar version migration cheatsheet

When you upgrade the vendored `datastar.min.js`, do all of this in one commit:

1. **Replace the bundle:** drop the new `datastar.min.js` into `static/`. Verify the banner version comment.
2. **Flip every `data-bind-*` and `data-on-*` to colon form** in views/templates (§3.2). The kebab form is silently inert in v1.0.x. This is the bug that costs you the most time if you skip it — controls just don't react.
3. **Sweep the SSE vocabulary** in handlers: `s/datastar-merge-fragments/datastar-patch-elements/g`, `s/data: fragments /data: elements /g`, `s/data: mergeMode /data: mode /g`.
4. **Sweep the request shape** for `@get` handlers: stop reading flat `Query<T>`, start reading `?datastar=<json>` envelope (§3.3).
5. **Sweep the request shape** for `@post` handlers: replace `Form<HashMap<String, String>>` with `Json<serde_json::Map<String, Value>>` and coerce types (§3.3).
6. **Smoke-test in the browser** *every* Datastar surface — search, autosave, validation, comment streams, toasts. The failures are silent so you have to look.
7. **Build a tiny reproducer crate** (10 minutes) when something doesn't work. The minimal-Axum + minimal-Maud + vendored-bundle setup isolates whether the issue is your stack or your app. Mine lives at `/tmp/ds-min/` and helped pin the colon-syntax requirement after several wrong hypotheses.
8. **Update the skill or your team docs** with the protocol delta. Future-you needs the cheatsheet.

Skipping any of these leaves the app in a state where some surfaces work, others silently don't.
