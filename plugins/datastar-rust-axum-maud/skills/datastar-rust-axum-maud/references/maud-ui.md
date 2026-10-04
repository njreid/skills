# Maud UI, Assets, And Runtime Patterns

Use this for Maud template syntax, static assets, theming, web components, layout, and Justfile/runtime traps.

## Project Shape

Typical layout:

```text
my-app/
├── Cargo.toml
├── kdl/
├── policies/
├── static/
│   ├── datastar.min.js
│   └── fonts/
├── data/
└── src/
    ├── main.rs
    ├── views.rs
    ├── handlers.rs
    ├── store.rs
    ├── auth.rs
    ├── cel_eval.rs
    └── seed.rs
```

Run binaries from the project dir if relative paths (`kdl/`, `policies/`, `static/`, `data/`) matter.

## Layout Function

```rust
use maud::{html, Markup, PreEscaped, DOCTYPE};

pub fn layout(title: &str, body: Markup) -> Markup {
    html! {
        (DOCTYPE)
        html lang="en" data-theme="dark" {
            head {
                meta charset="utf-8";
                meta name="viewport" content="width=device-width, initial-scale=1";
                title { (title) }
                link rel="stylesheet" href="/static/pico.min.css";
                script type="module" src="/static/datastar.min.js" {}
                style { (PreEscaped(STYLES)) }
            }
            body { main.container { (body) } }
        }
    }
}
```

## Maud Syntax Gotchas

Rust 2021 can reject `tag#id` shorthand for some tag names:

```rust
// Bad
input#global-search.search-input type="text";

// Good
input.search-input id="global-search" type="text";
```

Hyphenated custom elements cannot be Maud tags. Use `PreEscaped` wrappers around safely escaped content:

```rust
(PreEscaped(r#"<schema-block lang="kdl">"#))
(src)
(PreEscaped("</schema-block>"))
```

Conditional classes:

```rust
class={ @if active { "tab on" } @else { "tab off" } }
```

Dynamic attributes:

```rust
input data-bind=(field.name);
a href={ "/d/" (domain) "/" (kind) "/" (id) } { "Open" }
```

Do not write `data-bind="(field_name)"`; that is a literal string.

## Components

Prefer one function per component or view:

```rust
pub fn status_badge(label: &str, tone: &str) -> Markup {
    html! { span class={ "badge is-" (tone) } { (label) } }
}
```

For desktop/mobile variants of the same component, pass ids in:

```rust
pub fn footer(id: &str, active: bool) -> Markup {
    html! { footer id=(id) data-active=(active.to_string()) {} }
}
```

## Static Assets

Vendor runtime JS/CSS/fonts for deployable apps. Use `include_str!` / `include_bytes!` for bundled assets or `ServeDir` for static directories:

```rust
const DATASTAR: &str = include_str!("../static/datastar.min.js");
```

Google Fonts need a browser-like user agent when fetching CSS; otherwise you may not get the woff2 URLs you expect. Reference local fonts:

```css
@font-face {
  font-family: "Kanit";
  font-weight: 700;
  font-display: swap;
  src: url("/static/fonts/kanit-700.woff2") format("woff2");
}
```

## Theming And Fixed UI

Use CSS variables layered on `[data-theme]`:

```css
[data-theme="dark"] {
  color-scheme: dark;
  --u-bg: #0b1020;
  --u-bg-elev: #111729;
  --u-fg: #e5e7eb;
  --u-border: #1f2937;
  --u-accent: #60a5fa;
}
```

For fixed footers, add bottom padding or grid rows so content is not hidden underneath.

## Web Components

Use custom elements for browser-local rendering like code highlighting, charts, or diagrams:

```js
class SchemaBlock extends HTMLElement {
  connectedCallback() {
    const lang = this.getAttribute('lang') || 'kdl';
    const code = this.textContent.replace(/^\n+/, '').replace(/\s+$/, '');
    this.innerHTML = '<pre><code>' + code + '</code></pre>';
  }
}
if (!customElements.get('schema-block')) {
  customElements.define('schema-block', SchemaBlock);
}
```

Provide pre-JS CSS so the element is readable before upgrade.

## Justfile CWD Trap

`cargo run --manifest-path app/Cargo.toml` does not change the binary's working directory. If relative paths matter:

```just
dev:
    cd app && cargo run

check:
    cargo check --manifest-path app/Cargo.toml
```
