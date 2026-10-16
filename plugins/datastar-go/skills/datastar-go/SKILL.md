---
name: datastar-go
description: Use when building web UIs with the Datastar hypermedia framework and a Go backend — driven by SSE, not REST or gRPC. Use when generating HTML handlers, data-* attributes, SSE streams, or wiring signals between Go and the browser.
---

# Datastar + Go

## Overview

Datastar is a hypermedia framework: the **backend owns state and drives the frontend** by streaming HTML patches and signal updates over SSE. The browser never calls a REST API — it sends signals *up* via fetch actions and receives rendered HTML *down* via `text/event-stream`.

**Architecture rule:** No REST endpoints. No gRPC. Every interaction is either:
- **Command** → browser fires `@get/@post/@put/@delete`, signals travel as query-params or JSON body
- **Query result** → server streams `datastar-patch-elements` / `datastar-patch-signals` events back

---

## Stack

- **Router:** `github.com/go-chi/chi/v5`
- **Templates:** `github.com/a-h/templ` — compile-time type-safe HTML components
- **SDK:** `github.com/starfederation/datastar-go/datastar`

```bash
go get github.com/go-chi/chi/v5 github.com/a-h/templ github.com/starfederation/datastar-go
```

### Handler struct pattern

Group related handlers on a struct. Use `sync/atomic.Pointer` for zero-downtime hot-reload of in-memory state:

```go
type Handler struct {
    store atomic.Pointer[store.Store]
    db    *db.DB
}

func NewHandler(st *store.Store, d *db.DB) *Handler {
    h := &Handler{db: d}
    h.store.Store(st)
    return h
}

// SwapStore atomically replaces in-memory state — safe to call from a watcher goroutine.
func (h *Handler) SwapStore(st *store.Store) { h.store.Store(st) }
```

Always load the store at the top of each handler and guard nil:
```go
st := h.store.Load()
if st == nil { return }
```

### Shared signal structs

Define signal structs once and reuse them across handlers. Put them in the package-level handler file:

```go
type querySignals  struct { Query string `json:"query"` }
type focusSignals  struct { FocusedID int `json:"focusedId"`; FocusedType string `json:"focusedType"` }
type filterSignals struct { FilterType string `json:"filterType"`; FilterValue string `json:"filterValue"` }
```

Use `_ = datastar.ReadSignals(r, &sigs)` when missing/empty signals are acceptable (not an error condition).

Underscore JSON tags keep signals client-only — they're never sent to the backend:
```go
type dottedSignals struct {
    DottedID int     `json:"dottedId"`
    PopoverX float64 `json:"_popoverX"` // client-only, never sent
    PopoverY float64 `json:"_popoverY"` // client-only, never sent
}
```

### Page load pattern

Render the full initial page state **server-side** on the page GET handler — no `data-init` needed for bootstrap. Use `data-init="@get(...)"` only for genuinely deferred/lazy content.

Use a `PageData` struct to collect everything the template needs, including pre-rendered sidebar HTML:

```go
type PageData struct {
    FocusedID          int
    HighlightIDs       []int
    AncestorIDs        []int
    InitialSidebarHTML string // pre-rendered to avoid flash of empty state
}

func (h *Handler) HandlePage(w http.ResponseWriter, r *http.Request) {
    st := h.store.Load()
    pd := PageData{}

    if st != nil {
        if id, ok := st.ItemIDBySlug(r.URL.Query().Get("slug")); ok {
            pd.FocusedID = id
            pd.InitialSidebarHTML = renderHTML(r.Context(), templates.Sidebar(st.Item(id)))
        }
    }

    w.Header().Set("Content-Type", "text/html; charset=utf-8")
    Page(pd).Render(r.Context(), w)
}
```

**Pre-render initial sidebar/breadcrumb** on the page GET so the first paint isn't blank. SSE handlers only handle updates:

```go
// renderHTML renders a templ component to string, returning "" on error.
func renderHTML(ctx context.Context, c templ.Component) string {
    s, _ := templ.ToGoHTML(ctx, c)
    return string(s)
}
```

In the templ template, inject pre-rendered HTML with `templ.Raw`:
```go
templ Page(d PageData) {
    // Embed all initial signals in the body tag:
    <body data-signals={ fmt.Sprintf(`{focusedId:%d,highlightIds:%s}`, d.FocusedID, toJSON(d.HighlightIDs)) }>
        <div id="right-sidebar">
            if d.InitialSidebarHTML != "" {
                @templ.Raw(d.InitialSidebarHTML)
            } else {
                <p>Click a node to see details.</p>
            }
        </div>
    </body>
}
```

### Action handler pattern

Every handler responding to a Datastar action (`@get/@post/...`):
1. `datastar.ReadSignals(r, &sigs)` — unpack incoming signals
2. Guard early: return before `NewSSE` if there's nothing to send
3. `sse := datastar.NewSSE(w, r)` — sets `Content-Type: text/event-stream`
4. Render templ component to string, then stream patches

```go
func (h *Handler) HandleDetail(w http.ResponseWriter, r *http.Request) {
    var sigs focusSignals
    _ = datastar.ReadSignals(r, &sigs)

    // Early return BEFORE NewSSE — no need to open SSE stream if nothing to send.
    if sigs.FocusedID == 0 { return }

    st := h.store.Load()
    if st == nil { return }

    item, ok := st.Item(sigs.FocusedID)
    if !ok { return }

    sse := datastar.NewSSE(w, r)
    html, _ := templ.ToGoHTML(r.Context(), templates.Sidebar(item))
    sse.PatchElements(string(html),
        datastar.WithSelector("#right-sidebar"),
        datastar.WithMode(datastar.ElementPatchModeInner),
    )
}
```

**Signals-only response** — when no HTML needs updating, just patch signals:
```go
sse := datastar.NewSSE(w, r)
sse.MarshalAndPatchSignals(map[string]any{
    "highlightIds": result.IDs,
    "ancestorIds":  result.AncestorIDs,
})
```

**Inline literal HTML** is fine for trivial cases:
```go
sse.PatchElements(`<p class="empty">Not found.</p>`,
    datastar.WithSelector("#sidebar"),
    datastar.WithMode(datastar.ElementPatchModeInner),
)
```

**`ExecuteScript`** for Web Component method calls or JS that can't be expressed as a signal patch:
```go
subtreesJSON, _ := json.Marshal(result.Subtrees)
sse.ExecuteScript(fmt.Sprintf(`document.getElementById('tree')?.mergeSubtrees(%s)`, subtreesJSON))
```

**Multiple patches per SSE response:** A single handler can call `PatchElements` and `MarshalAndPatchSignals` multiple times. The client applies them in order. Useful for updating sidebar + breadcrumb in one round trip:

```go
sse := datastar.NewSSE(w, r)
html, _ := templ.ToGoHTML(r.Context(), templates.Sidebar(item))
sse.PatchElements(string(html), datastar.WithSelector("#right-sidebar"), datastar.WithMode(datastar.ElementPatchModeInner))
crumbHTML, _ := templ.ToGoHTML(r.Context(), templates.Breadcrumb(items))
sse.PatchElements(string(crumbHTML), datastar.WithSelector("#breadcrumb"), datastar.WithMode(datastar.ElementPatchModeOuter))
```

**Streaming / long-lived handlers:** Use a `time.Ticker` loop with `context.Done()` to push incremental updates. Use `WithSelector` + `WithMode(datastar.ElementPatchModeInner)` to target a container:

```go
r.Get("/stream", func(w http.ResponseWriter, r *http.Request) {
    sse := datastar.NewSSE(w, r)
    ctx := r.Context()
    ticker := time.NewTicker(time.Second)
    defer ticker.Stop()

    for {
        select {
        case <-ctx.Done():
            return
        case <-ticker.C:
            html, _ := templ.ToGoHTML(r.Context(), chartComponent(getData()))
            sse.PatchElements(string(html),
                datastar.WithSelector("#chart-wrap"),
                datastar.WithMode(datastar.ElementPatchModeInner),
            )
        }
    }
})
```

Trigger from the HTML with `data-init`:

```html
<div id="chart-wrap" data-init="@get('/stream')"></div>
```

### templ component example

```go
// counter.templ
templ counterComponent(count int) {
    <div id="counter">{ strconv.Itoa(count) }</div>
}

// page.templ — embed data-signals for initial state
templ page(state *State) {
    <!DOCTYPE html>
    <html>
    <head>
        <script type="module" src="https://cdn.jsdelivr.net/gh/starfederation/datastar@v1.0.1/bundles/datastar.js"></script>
    </head>
    <body data-signals={ fmt.Sprintf(`{count: %d}`, state.Count) }>
        @counterComponent(state.Count)
        <button data-on:click="@post('/increment')">+1</button>
    </body>
    </html>
}
```

---

## Frontend: data-* Attribute Reference

### Signals (state)

| Attribute | Purpose |
|---|---|
| `data-signals:foo="1"` | Define/patch signal `$foo` |
| `data-signals="{foo: 1, bar: 2}"` | Patch multiple signals |
| `data-signals:foo.bar="1"` | Nested signal (dot notation) |
| `data-bind:foo` | Two-way bind input → signal `$foo` |
| `data-computed:total="$a + $b"` | Read-only derived signal |

Signal names prefixed with `_` (e.g. `$_temp`) are **not sent to the backend** by default.

### Reactivity

| Attribute | Purpose |
|---|---|
| `data-text="$foo"` | Set element text to signal value |
| `data-attr:disabled="$loading"` | Bind any HTML attribute to expression |
| `data-show="$isOpen"` | Show/hide element |
| `data-class:active="$isActive"` | Toggle CSS class |
| `data-effect="$x = $y + 1"` | Side effect — runs on load + signal change |
| `data-ref:el` | Create signal holding reference to element |

### Actions (backend calls)

```html
<!-- GET — signals sent as query param ?datastar={...} -->
<button data-on:click="@get('/api/items')">Load</button>

<!-- POST/PUT/DELETE — signals sent as JSON body -->
<button data-on:click="@post('/api/items')">Save</button>
<button data-on:click="@delete('/api/items')">Delete</button>

<!-- Filter which signals are sent -->
<button data-on:click="@post('/api', {filterSignals: {include: /^form\./}})">Submit</button>

<!-- Show loading state while in-flight -->
<button data-on:click="@post('/api')"
        data-indicator:saving
        data-attr:disabled="$saving">Save</button>
```

### Events & modifiers

```html
<!-- Debounce input -->
<input data-on:input__debounce.300ms="@post('/search')">

<!-- Throttle scroll -->
<div data-on:scroll__throttle.100ms="@get('/more')">

<!-- Run once on mount -->
<div data-init="@get('/bootstrap')"></div>

<!-- Intersect viewport (lazy load) -->
<div data-on-intersect__once="@get('/load-more')"></div>
```

### DOM patching control

```html
<!-- Prevent morph on this element -->
<div data-ignore-morph>...</div>

<!-- Preserve attribute during morph -->
<details open data-preserve-attr="open">...</details>
```

---

## CQRS Flow Pattern

```
Browser                          Go Handler (chi route)
──────                           ──────────────────────
GET /                  ──────►  templ.Handler(page(state)).ServeHTTP(w, r)
                       ◄─────   full HTML, signals embedded in data-signals

data-on:click="@post('/cmd')"
  └─ signals JSON body ──────►  ReadSignals(r, &store)
                                 // mutate state
                                 sse := NewSSE(w, r)
                                 html, _ := templ.ToGoHTML(ctx, component(state))
                                 sse.PatchElements(string(html))
                        ◄─────   sse.MarshalAndPatchSignals(...)
DOM morphed, signals patched
```

**Commands** (mutate): `@post`, `@put`, `@delete` — signals sent as JSON body.  
**Queries** (read): `@get` — signals sent as query param `?datastar=<json>`.

---

## SSE Event Format (raw, for debugging)

```
event: datastar-patch-elements
data: elements <div id="foo">Hello</div>

event: datastar-patch-elements
data: selector #target
data: mode inner
data: elements <p>New content</p>

event: datastar-patch-signals
data: signals {count: 5, loading: false}

event: datastar-patch-signals
data: onlyIfMissing true
data: signals {defaults: true}
```

Patch modes: `outer` (default, morph), `inner`, `replace`, `prepend`, `append`, `before`, `after`, `remove`.

---

## Hot-Reload / Live Data Pattern

Use `sync/atomic.Pointer` + a file watcher goroutine to hot-reload data without restarting:

```go
// watcher goroutine — debounce rapid file events, then swap the store
func watchAndReload(dataDir string, debounce time.Duration, h *Handler) {
    w, _ := fsnotify.NewWatcher()
    defer w.Close()
    filepath.WalkDir(dataDir, func(p string, d fs.DirEntry, _ error) error {
        if d.IsDir() { w.Add(p) }
        return nil
    })

    timer := time.NewTimer(0)
    <-timer.C // drain initial fire

    for {
        select {
        case ev := <-w.Events:
            if ev.Has(fsnotify.Write) || ev.Has(fsnotify.Create) || ev.Has(fsnotify.Remove) {
                if !timer.Stop() { select { case <-timer.C: default: } }
                timer.Reset(debounce)
            }
        case <-timer.C:
            if st, err := loadStore(dataDir); err == nil {
                h.SwapStore(st)
            }
        }
    }
}
```

Handlers never hold the store pointer between requests — always call `h.store.Load()` fresh.

---

## Tao of Datastar (key principles)

- **State lives on the backend.** Frontend signals are for UI interaction only (toggles, form inputs). Don't model app state client-side.
- **Patch fat, trust morphing.** Send large HTML chunks (even `<html>` root); morphing diffs only what changed.
- **Signals sparingly.** Only use `data-signals` for user input and sending data to the backend.
- **SSE is just HTTP.** No WebSockets, no special infra. `text/event-stream` with Brotli compression if needed.
- **Compress.** SSE+Brotli can achieve 200:1 compression ratios on repeated HTML.
- **Embed initial state in `data-signals`.** Bake all initial signal values into the `<body>` tag on page load — don't wait for a `data-init` roundtrip. Use `fmt.Sprintf` in a templ component to interpolate Go values.
- **Early-return before `NewSSE`** when there's nothing to send. Opening an SSE stream and closing it immediately still writes headers; better to return 200 with no body for no-op handlers.
- **One SSE response can carry multiple patches.** Chain `PatchElements` + `MarshalAndPatchSignals` calls to update sidebar + signals in one request.

---

## Common Mistakes

| Mistake | Fix |
|---|---|
| `datastar.WithPatchElementsSelector(...)` / `WithPatchElementsMergeMode(...)` | These don't exist. Use `datastar.WithSelector(...)` and `datastar.WithMode(datastar.ElementPatchModeInner)` |
| Adding a `Content-Type: application/json` endpoint | Use `NewSSE` — all Datastar responses are SSE |
| Mutating signals client-side to track server state | Push state from backend via `MarshalAndPatchSignals` |
| Forgetting element IDs on morphing targets | Every top-level patched element needs a stable `id` |
| Using `@get` to send mutations | `@get` for reads, `@post/@put/@delete` for mutations |
| Underscore signals not arriving on backend | By design — use non-underscore names for server-bound data |
| `data-init` + `data-indicator` order wrong | Put `data-indicator` before `data-init` in the DOM |
| SSE streaming silently drops with empty response | `datastar.NewSSE` calls `Flush()` on the `ResponseWriter`. Any middleware that wraps `ResponseWriter` must forward `Flush()` or SSE will silently drop. Implement `http.Flusher` on your recorder: `func (r *rec) Flush() { if f, ok := r.ResponseWriter.(http.Flusher); ok { f.Flush() } }` |
| JS module returns HTML (MIME error, component silently fails to load) | Go's `http.ServeMux` catch-all (`/prefix/`) intercepts all sub-paths including static asset requests. Register explicit routes for JS files (`GET /prefix/app.js`) **before** the catch-all, or use a path prefix that doesn't overlap with page routes. |

## Web Components + Datastar

Datastar works cleanly alongside Web Components with Shadow DOM. The component is a black box — Datastar never morphs its internals.

### CustomEvents must use `composed: true`

Events emitted inside Shadow DOM are stopped at the shadow root by default. To let Datastar's `data-on:*` listeners on the host element receive them, always set `composed: true`:

```js
this.dispatchEvent(new CustomEvent("node-focused", {
    detail: { id },
    bubbles: true,
    composed: true,  // required — without this, data-on:node-focused never fires
}));
```

### Wiring signals → element properties via `data-effect`

Datastar's `data-effect` expression context has full DOM access. Use it to push signal changes into Web Component property setters:

```html
<org-tree
    id="tree"
    data-on:node-focused="$focusedId = evt.detail.id; @get('/employee')"
    data-effect="document.getElementById('tree').highlightIds = $highlightIds"
></org-tree>
```

The property setter on the component handles the internal re-render — no MutationObserver or polling needed.

### D3 inside a Web Component — update selection pitfall

D3's data join only runs inner HTML builders (e.g. `#buildNodeHTML`) on the `enter()` selection. If the component re-renders on property changes, `update` selections won't rebuild element internals — only reposition them. Any state that should reflect after re-render (button labels, CSS classes) must be synced in a separate pass after every render:

```js
#render() {
  // D3 join — enter() builds DOM, merge() repositions
  const sel = d3.select(this.#g).selectAll('foreignObject').data(nodes, d => d.id);
  sel.enter().append('foreignObject').each((d, i, els) => this.#buildNode(d, els[i]));
  sel.merge(entered).attr('x', d => d.y).attr('y', d => d.x);
  sel.exit().remove();

  // Explicit sync pass — enter() won't re-run for existing nodes
  this.#syncButtonState();
  this.#applyHighlights();
}

### Signal schema for Web Component integration

Keep the signal surface minimal. Signals prefixed with `_` stay client-only (never sent to backend):

```json
{
  "highlightIds": [],    // pushed to component via data-effect; set by filter/search SSE
  "focusedId": null,     // set by node-focused CustomEvent; sent to employee-detail SSE
  "query": "",           // search input — sent to backend
  "_sidebarWidth": 280   // local-only UI state
}
```

Zoom/pan/expand state owned entirely by the component — no signals needed for those.
