# Axum, State, Stores, And Streams

Use this for Axum routing/extractors, app state, event-sourced stores, broadcast channels, long-lived SSE, and minimum app skeletons.

## Axum Version Routing

Axum 0.7 uses `:param`; Axum 0.8 uses `{param}`:

```rust
.route("/d/:domain/:kind/:id", get(detail))      // 0.7
.route("/d/{domain}/{kind}/{id}", get(detail))   // 0.8
```

Check `Cargo.toml` before changing route syntax.

## Extractors

| Want | Use |
|---|---|
| URL path params | `Path<(String, String, Uuid)>` |
| Query string | `Query<HashMap<String, String>>` or `Query<MyStruct>` |
| HTML form body | `Form<HashMap<String, String>>` |
| Datastar v1 POST body | `Json<serde_json::Map<String, Value>>` |
| Optional JSON | `Option<Json<Value>>` |
| State | `State<AppState>` |
| Raw headers | `HeaderMap` |

For Datastar v1 GET, use `Query<HashMap<String, String>>` and parse the `datastar` envelope.

## AppState

Use `Arc` fields so `Clone` is cheap:

```rust
#[derive(Clone)]
pub struct AppState {
    pub schema: Arc<Workspace>,
    pub store: Arc<Store>,
    pub auth: Arc<AuthEngine>,
}
```

Spawn background tasks after `.with_state(state.clone())` and before `axum::serve`.

## Cookies

For MVP login/session switching, manual cookie parsing is enough:

```rust
fn current_user_id(headers: &HeaderMap) -> Option<Uuid> {
    let cookie = headers.get("cookie")?.to_str().ok()?;
    for kv in cookie.split(';').map(str::trim) {
        if let Some(value) = kv.strip_prefix("mvp_user=") {
            return Uuid::parse_str(value).ok();
        }
    }
    None
}
```

Set with `SET_COOKIE`; keep `Path=/`, `HttpOnly`, and `SameSite=Lax` unless the app needs otherwise.

## Event-Sourced Store

Pattern: append-only log, in-memory projection, broadcast channel.

```rust
pub struct Store {
    log_path: PathBuf,
    inner: RwLock<Inner>,
    broadcast: tokio::sync::broadcast::Sender<Event>,
}
```

Open by replaying the log. Append by writing to disk, applying to projection, then broadcasting. Drop locks before broadcasting:

```rust
fn append<F: FnOnce(u64) -> Event>(&self, f: F) -> Result<Event> {
    let mut inner = self.inner.write();
    let seq = inner.next_seq;
    inner.next_seq += 1;
    let evt = f(seq);
    writeln!(
        OpenOptions::new().create(true).append(true).open(&self.log_path)?,
        "{}",
        serde_json::to_string(&evt)?
    )?;
    apply_event(&mut inner, &evt);
    inner.events.push(evt.clone());
    drop(inner);
    let _ = self.broadcast.send(evt.clone());
    Ok(evt)
}
```

Handle `RecvError::Lagged` by continuing. Durable truth is the log; live UI is best-effort.

## Long-Lived SSE

Use `Sse::new(...).keep_alive(...)` for real streams:

```rust
use async_stream::stream;
use axum::response::sse::{Event, KeepAlive, Sse};
use std::time::Duration;

pub async fn entity_stream(State(state): State<AppState>, Path(id): Path<Uuid>) -> impl IntoResponse {
    let store = state.store.clone();
    let id = id.to_string();

    let s = stream! {
        let mut rx = store.subscribe();
        loop {
            match rx.recv().await {
                Ok(evt) if matches_filter(&evt, &id) => {
                    let frag = render_fragment(&evt);
                    let payload = format!(
                        "selector #entity-events\nmode append\nelements {}",
                        frag.into_string().replace('\n', " ")
                    );
                    yield Ok::<_, std::convert::Infallible>(
                        Event::default().event("datastar-patch-elements").data(payload)
                    );
                }
                Ok(_) => {}
                Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
            }
        }
    };

    Sse::new(s).keep_alive(KeepAlive::new().interval(Duration::from_secs(15)))
}
```

## Minimum App Skeleton

```rust
mod auth;
mod handlers;
mod store;
mod views;

use axum::{routing::{get, post}, Router};
use std::sync::Arc;
use tower_http::services::ServeDir;

#[derive(Clone)]
pub struct AppState {
    pub store: Arc<store::Store>,
    pub auth: Arc<auth::AuthEngine>,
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
        .nest_service("/static", ServeDir::new("static"))
        .with_state(state.clone());

    tokio::spawn(async move { background_task(state).await; });

    let listener = tokio::net::TcpListener::bind("127.0.0.1:7470").await?;
    axum::serve(listener, app).await?;
    Ok(())
}
```
