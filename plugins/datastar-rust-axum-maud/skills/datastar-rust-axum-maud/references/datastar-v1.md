# Datastar v1 Reference

Use this when working on Datastar bindings, live validation, one-shot patches, streams, responsive duplicate patch targets, or migrations from beta versions.

## Binding And Actions

An input without `data-bind` does not publish its value to a signal. Pair inputs with bindings:

```rust
input type="text" name="title"
    "data-bind:title"
    "data-on:input"="@post('/validate/title')";
```

Datastar v1 plugin arguments use colon syntax. In Maud, quote attributes that contain `:`:

```rust
input.search-input
    "data-bind:q"
    "data-on:input"="@get('/search')";
```

For dynamic signal names, use the explicit value form:

```rust
input data-bind=(field.name) "data-on:input"=(format!("@post('{}')", url));
```

Do not use beta-style kebab attributes like `data-bind-q` or `data-on-input`; v1 silently ignores them.

## Request Shapes

Datastar v1 GET sends all signals in one query key:

```text
?datastar=<urlencoded JSON object>
```

Decode it manually before plucking fields:

```rust
pub fn parse_signals_get(query: &HashMap<String, String>) -> serde_json::Value {
    query
        .get("datastar")
        .and_then(|env| serde_json::from_str(env).ok())
        .unwrap_or(serde_json::Value::Object(serde_json::Map::new()))
}
```

Datastar v1 POST/PUT/PATCH/DELETE sends the full signal store as JSON:

```rust
pub async fn save(Json(body): Json<serde_json::Map<String, serde_json::Value>>) -> Response {
    let title = body.get("title").and_then(|v| v.as_str()).unwrap_or("");
    /* coerce and validate */
}
```

Do not use `Query<MySignals>` for v1 GET or `Form<HashMap<_, _>>` for v1 POST unless the vendored bundle is a legacy beta.

## SSE Patch Vocabulary

For Datastar v1:

```text
event: datastar-patch-elements
data: selector #target-id
data: mode append
data: elements <li>...</li>

```

Selector and mode are optional. Default id-based patching is often enough if the fragment root has a unique `id`.

Beta.11 used `datastar-merge-fragments`, `data: fragments`, and `data: mergeMode`. Mixing beta server vocabulary with a v1 client fails silently.

## One-Shot Patch Helper

Prefer a content-length-bounded one-shot response for normal UI patches:

```rust
use axum::http::header;
use axum::response::{IntoResponse, Response};
use maud::Markup;

pub fn sse_patch_elements(elements: Markup, selector: Option<&str>, mode: Option<&str>) -> Response {
    let mut body = String::from("event: datastar-patch-elements\n");
    if let Some(selector) = selector {
        body.push_str(&format!("data: selector {}\n", selector));
    }
    if let Some(mode) = mode {
        body.push_str(&format!("data: mode {}\n", mode));
    }
    body.push_str(&format!(
        "data: elements {}\n\n",
        elements.into_string().replace('\n', " ")
    ));
    (
        [
            (header::CONTENT_TYPE, "text/event-stream"),
            (header::CACHE_CONTROL, "no-cache"),
        ],
        body,
    )
        .into_response()
}
```

Use `Sse::new(...).keep_alive(...)` for genuinely long-lived streams. One-shot `Sse::new(stream! { yield once; })` can produce incomplete chunked encoding in Chrome.

## Patch Target Hygiene

Datastar patches are DOM replacement operations. Treat patch targets like API boundaries.

Rules:

- Every `id` must be globally unique, including hidden desktop/mobile copies.
- Patch both responsive variants explicitly if both exist.
- Pass ids into component functions instead of hardcoding them.
- Use delegated JS for controls inside patched regions.
- Do not mix Datastar signal state and imperative DOM state for the same toggle.

Good pattern:

```rust
fn voice_footer(id: &str, active: bool) -> Markup {
    html! { footer.voice-footer id=(id) data-active=(active.to_string()) { /* ... */ } }
}

patch(html! {
    (voice_footer("voice-footer-mobile", true))
    (voice_footer("voice-footer-desktop", true))
}, is_datastar(&headers))
```

Delegated listener:

```js
document.addEventListener('click', (e) => {
  const button = e.target.closest?.('.workflow-expand');
  if (!button) return;
  document.body.classList.toggle('workflow-expanded');
});
```

Duplicate-id smoke test:

```js
[...document.querySelectorAll('[id]')]
  .map(el => el.id)
  .filter((id, i, ids) => ids.indexOf(id) !== i)
```

## Vanilla JS Boundary

Use small vanilla JS for browser-local behavior: keyboard shortcuts, click-outside close, resize handles, marker animations, mobile drawers. Datastar is best for server-backed state and HTML patches.

Keep JS listeners delegated or attach them to stable ancestors when affected nodes can be replaced.

## Common Bugs

| Symptom | Real cause | Fix |
|---|---|---|
| Input change always validates empty value | Missing `data-bind` | Bind the input signal |
| No network request on type/click | Kebab `data-on-input` / `data-bind-q` under v1 | Use quoted colon attributes |
| GET handler sees `q == None` | v1 sends one `datastar` envelope | Parse the envelope JSON |
| POST handler returns 415/400 | Handler expects form body | Use `Json<Map<String, Value>>` |
| SSE network succeeds but DOM does not update | Wrong event vocabulary or raw newlines | Use v1 names and strip newlines |
| Hidden mobile/desktop copy updates | Duplicate ids | Unique ids; patch both variants |
| Button works before patch, not after | Direct JS listener lost on replacement | Use delegated JS |
| One-shot SSE fails with chunked encoding error | One-shot `Sse::new` stream | Use static `(headers, body)` one-shot |

## Migration Checklist

When upgrading the vendored Datastar bundle:

1. Replace `static/datastar.min.js` and verify its banner/version.
2. Flip `data-bind-*` and `data-on-*` to colon form.
3. Update SSE event/data vocabulary to `patch-elements` / `elements` / `mode`.
4. Update GET handlers to parse `?datastar=<json>`.
5. Update POST handlers to accept JSON signal-store bodies.
6. Browser smoke-test every Datastar surface. Failures are often silent.
