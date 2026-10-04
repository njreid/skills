# Cedar And CEL Integration

Use this for authorization, permission hints, workflow gates, and server-side validation expressions.

## Cedar Entities

For an MVP, rebuild `Entities` from the store on each request. Memoize only after measuring:

```rust
pub fn build_entities(store: &Store) -> Result<Entities> {
    let mut entities = Vec::new();

    for domain in &["eng", "people"] {
        let uid: EntityUid = format!("Domain::\"{}\"", domain).parse()?;
        entities.push(CedarEntity::new(uid, HashMap::new(), HashSet::new())?);
    }

    // users with parents from memberships
    // resources with parent = Domain
    // attrs = ABAC fields like assignee, created_by, amount

    Entities::from_entities(entities, None).map_err(|e| anyhow!("{e}"))
}
```

## Verb Set

Six verbs cover most product surfaces:

- `View`
- `Read`
- `Propose`
- `Commit`
- `Execute`
- `Admin`

Map to Cedar actions like `Action::"View"`. Re-check on the server for every command.

## Permission Hints

Permission bitmasks/signals are UI hints only. They can hide disabled controls and reduce latency, but every inbound command must run the same Cedar check before mutating state.

Good flow:

1. Render UI with visible affordances based on effective verbs.
2. User proposes/commits/executes through Datastar or form post.
3. Handler rehydrates principal/resource/action.
4. Handler calls Cedar.
5. Handler appends event or returns denial fragment.

## CEL Validation

Compile and execute expressions against typed values:

```rust
use cel_interpreter::{Context, Program, Value as Cel};

fn run(expr: &str, value: &serde_json::Value) -> Result<bool> {
    let prog = Program::compile(expr).map_err(|e| anyhow!("compile: {e}"))?;
    let mut ctx = Context::default();
    bind_value(&mut ctx, "value", value);
    let result = prog.execute(&ctx).map_err(|e| anyhow!("execute: {e}"))?;
    Ok(matches!(result, Cel::Bool(true)))
}
```

Coerce string-form numbers before binding when the schema says the field is numeric:

```rust
let coerced = match (&field_type, &raw) {
    (FieldType::Int, Value::String(s)) => {
        s.parse::<i64>().map(Value::from).unwrap_or(Value::Null)
    }
    _ => raw,
};
```

For `check { case ... }` style validation, the first matching case wins. Order from most severe to least severe, e.g. reject before warn before accept.

## Common Bugs

| Symptom | Cause | Fix |
|---|---|---|
| UI allows a denied command | Permission signal treated as authority | Re-run Cedar in the handler |
| Cedar request constructor fails | Version-specific API mismatch | Check rustdoc for the exact `cedar-policy` version |
| CEL numeric comparison rejects valid input | Bound `"37"` as string | Coerce by schema field type first |
| Wrong validation message wins | Broad warn case before reject case | Order cases most-severe first |
