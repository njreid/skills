---
name: picocss
description: Use when building web UIs with PicoCSS — the semantic, classless-first CSS framework. Use when styling HTML without utility classes, applying dark/light theming via data-theme, customizing CSS variables (--pico-*), configuring via Sass, or using PicoCSS components (accordion, modal, card, nav, tooltip, group, dropdown).
---

# PicoCSS

## Overview

PicoCSS is a minimal CSS framework that styles semantic HTML directly — no utility classes needed. Every native HTML element gets sensible, responsive defaults. Customize via 130+ CSS custom properties or recompile with Sass.

**Core philosophy:** Write valid semantic HTML. Pico handles the rest.

## Installation

```html
<!-- CDN — default (azure) theme -->
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/@picocss/pico@2/css/pico.min.css">

<!-- Classless version — no .container needed -->
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/@picocss/pico@2/css/pico.classless.min.css">

<!-- Fluid classless version -->
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/@picocss/pico@2/css/pico.fluid.classless.min.css">
```

```shell
npm install @picocss/pico
```

## Starter Template

```html
<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/@picocss/pico@2/css/pico.min.css">
    <title>App</title>
  </head>
  <body>
    <main class="container">
      <h1>Hello</h1>
    </main>
  </body>
</html>
```

## Layout

### Container (default/class version)
```html
<main class="container">        <!-- centered, max-width responsive -->
<main class="container-fluid">  <!-- full-width with padding -->
```

### Classless version
`<header>`, `<main>`, `<footer>` inside `<body>` automatically become containers. No classes needed.

### Grid
```html
<div class="grid">
  <div>Column 1</div>
  <div>Column 2</div>
  <div>Column 3</div>
</div>
```

## Dark / Light Mode

Pico auto-detects `prefers-color-scheme`. Toggle manually with `data-theme`:

```html
<html data-theme="light">   <!-- force light -->
<html data-theme="dark">    <!-- force dark -->
<!-- omit for auto -->
```

Toggle via JS:
```js
document.documentElement.setAttribute('data-theme',
  document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark'
)
```

## CSS Variables (Theming)

All variables use `--pico-` prefix. Override globally in `:root` or locally on any selector.

### Key style variables (color-scheme independent)
```css
:root {
  --pico-font-family: system-ui, sans-serif;
  --pico-font-size: 100%;           /* base, scales via responsive typography */
  --pico-line-height: 1.5;
  --pico-font-weight: 400;
  --pico-border-radius: 0.25rem;
  --pico-border-width: 0.0625rem;
  --pico-spacing: 1rem;             /* base unit for padding/margin/gap */
  --pico-transition: 0.2s ease-in-out;
  --pico-form-element-spacing-vertical: 0.75rem;
  --pico-form-element-spacing-horizontal: 1rem;
  --pico-typography-spacing-vertical: 1rem;
}
```

### Key color variables (must be set per color scheme — see below)
```
--pico-primary               /* primary action color */
--pico-primary-background
--pico-primary-hover
--pico-primary-hover-background
--pico-primary-focus         /* focus ring */
--pico-primary-inverse       /* text on primary background */
--pico-background-color
--pico-color                 /* body text */
--pico-muted-color
--pico-card-background-color
--pico-form-element-background-color
--pico-form-element-border-color
```

### Scoped overrides
```css
/* Component-level override — doesn't affect the rest of the page */
.my-card {
  --pico-border-radius: 1rem;
  --pico-spacing: 1.5rem;
}
```

## Theming: Overriding Colors Correctly

Color variables must be set for BOTH light and dark schemes:

```css
/* Light (default) */
[data-theme="light"],
:root:not([data-theme="dark"]) {
  --pico-primary: #bd3c13;
  --pico-primary-background: #d24317;
  --pico-primary-hover: #942d0d;
  --pico-primary-hover-background: #bd3c13;
  --pico-primary-focus: rgba(189, 60, 19, 0.5);
  --pico-primary-inverse: #fff;
  --pico-text-selection-color: rgba(189, 60, 19, 0.25);
}

/* Dark (auto — respects OS setting) */
@media only screen and (prefers-color-scheme: dark) {
  :root:not([data-theme]) {
    --pico-primary: #f56b3d;
    --pico-primary-background: #d24317;
    --pico-primary-hover: #f8a283;
    --pico-primary-focus: rgba(245, 107, 61, 0.375);
    --pico-primary-inverse: #fff;
  }
}

/* Dark (forced via data-theme="dark") */
[data-theme="dark"] {
  --pico-primary: #f56b3d;
  --pico-primary-background: #d24317;
  --pico-primary-hover: #f8a283;
  --pico-primary-focus: rgba(245, 107, 61, 0.375);
  --pico-primary-inverse: #fff;
}
```

**Gotcha:** Dark mode needs two blocks — one for `prefers-color-scheme: dark` (auto) and one for `[data-theme="dark"]` (forced). Missing either breaks one path.

## Sass Customization

```scss
// Change built-in theme color (20 options)
@use "pico" with (
  $theme-color: "purple"  // amber azure blue cyan fuchsia green grey indigo
                           // jade lime orange pink pumpkin purple red sand
                           // slate violet yellow zinc
);
```

```scss
// Fully custom theme — exclude default, bring your own
@use "pico" with (
  $modules: ("themes/default": false)
);
@use "path/to/custom-theme";
```

```scss
// Lightweight build — disable unused modules (~50% smaller)
@use "pico" with (
  $enable-semantic-container: true,
  $enable-classes: false,
  $modules: (
    "content/code": false,
    "forms/input-color": false,
    "forms/input-date": false,
    "components/accordion": false,
    "components/modal": false,
    "components/tooltip": false,
  )
);
```

### Key Sass settings
| Variable | Default | Notes |
|---|---|---|
| `$theme-color` | `"azure"` | Built-in color palette |
| `$css-var-prefix` | `"--pico-"` | Change to avoid conflicts |
| `$enable-classes` | `true` | `false` = classless mode |
| `$enable-semantic-container` | `false` | `true` = `<header>`/`<main>`/`<footer>` are containers |
| `$enable-responsive-typography` | `true` | Font scales with viewport |
| `$enable-responsive-spacings` | `false` | Spacing scales with viewport |
| `$parent-selector` | `""` | Scopes all selectors under a parent |

## Components Quick Reference

| Component | HTML Pattern |
|---|---|
| **Card** | `<article>` element |
| **Accordion** | `<details><summary>` |
| **Modal** | `<dialog>` with JS `.showModal()` / `.close()` |
| **Nav** | `<nav><ul><li>` or `<nav><ul>` + `<ul>` for right-align |
| **Dropdown** | `<details role="list">` inside `<nav>` |
| **Group** | `<div role="group">` — joins inputs/buttons |
| **Progress** | `<progress value="50" max="100">` |
| **Loading** | `aria-busy="true"` on any element |
| **Tooltip** | `data-tooltip="text"` on any element |
| **Badge/Tag** | `<mark>` element |

```html
<!-- Card -->
<article>
  <header>Card header</header>
  <p>Content</p>
  <footer>Card footer</footer>
</article>

<!-- Modal -->
<dialog id="modal">
  <article>
    <header><button aria-label="Close" rel="prev" onclick="closeModal()"></button><h3>Title</h3></header>
    <p>Content</p>
  </article>
</dialog>
<button onclick="document.getElementById('modal').showModal()">Open</button>

<!-- Group (input + button joined) -->
<div role="group">
  <input type="text" placeholder="Search">
  <button>Go</button>
</div>

<!-- Loading state -->
<button aria-busy="true">Saving…</button>

<!-- Tooltip -->
<span data-tooltip="Helpful info">Hover me</span>
```

## Forms

Pico styles all native form elements automatically. No classes needed.

```html
<form>
  <label>Name<input type="text" placeholder="Your name"></label>
  <label>Email<input type="email" required></label>
  <label>
    <input type="checkbox" role="switch"> Enable notifications
  </label>
  <select>
    <option>Option A</option>
  </select>
  <input type="range" min="0" max="100">
  <button type="submit">Submit</button>
</form>
```

**Validation states:** Use `aria-invalid="true"` / `aria-invalid="false"`:
```html
<input type="text" aria-invalid="true">
<small>This field is required.</small>
```

## Buttons

```html
<button>Primary</button>
<button class="secondary">Secondary</button>
<button class="contrast">Contrast</button>
<button class="outline">Outline primary</button>
<button class="outline secondary">Outline secondary</button>
<a href="#" role="button">Link as button</a>
```

## RTL Support

```html
<html dir="rtl">
```

Pico flips spacing, borders, and layout automatically.

## Conditional Styling

Apply Pico only within a specific selector (avoids conflicts in mixed codebases):

```scss
@use "pico" with (
  $parent-selector: ".pico"
);
```

```html
<div class="pico">
  <!-- Pico styles apply here only -->
</div>
```

## Common Mistakes

| Mistake | Fix |
|---|---|
| Setting dark color vars only in `@media` block | Also add `[data-theme="dark"]` block |
| Setting light color vars only in `:root` | Use `[data-theme="light"], :root:not([data-theme="dark"])` |
| Expecting utility classes (`.flex`, `.mt-4`) | Pico has none — use real CSS or a companion utility lib |
| Using classless CDN but expecting `.container` | Classless uses `<main>` as container — no `.container` class |
| Custom `--pico-` vars not applying | Check specificity; vars on `:root` may be overridden by Pico's theme selectors |
| Forgetting `<meta name="color-scheme" content="light dark">` | Without it, browser chrome won't match Pico's auto dark mode |
