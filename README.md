# njreid/skills

Personal [Claude Code](https://docs.claude.com/en/docs/claude-code) skills.

Each top-level directory is a skill, structured the way Claude Code expects:

```
<skill-name>/
└── SKILL.md          # YAML frontmatter (name, description) + body
```

## Install

Drop any skill directory under `~/.claude/skills/`. Two common patterns:

### Whole-repo install (mirrors all skills into your skills dir)

```bash
# Fresh — no existing ~/.claude/skills:
git clone https://github.com/njreid/skills.git ~/.claude/skills

# Already have skills there? Clone alongside and symlink each one in:
git clone https://github.com/njreid/skills.git ~/skills-njreid
for d in ~/skills-njreid/*/; do
  name=$(basename "$d")
  ln -snf "$d" ~/.claude/skills/"$name"
done
```

`~/.claude/skills/` is Claude Code's per-user skills directory. Each subdirectory becomes a discoverable skill. After installing, `/skill <name>` invokes it.

### Cherry-pick one skill

```bash
git clone --depth 1 https://github.com/njreid/skills.git /tmp/skills
cp -r /tmp/skills/datastar-rust-axum-maud ~/.claude/skills/
rm -rf /tmp/skills
```

## Update

If you cloned the whole repo:

```bash
cd ~/.claude/skills && git pull
```

If you symlinked or cherry-picked, repeat the relevant install step — Claude Code re-reads SKILL.md on demand, no restart required.

## Skills in this repo

| Skill | Purpose |
| --- | --- |
| [`datastar-rust-axum-maud`](./datastar-rust-axum-maud/SKILL.md) | Building a Rust + Axum + Maud + Datastar (PicoCSS, Cedar, CEL) web app. Captures the structural patterns and the gotchas that bite if you don't know them — including the Datastar v1.0.x protocol delta from beta.11, the mandatory colon-syntax for bind/on plugins, the request-envelope shape (`?datastar=<json>`), and a two-helper SSE bridge that's simpler than the Rust SDK. |

## Authoring conventions

- One skill per top-level directory.
- `SKILL.md` is required, with YAML frontmatter:

  ```yaml
  ---
  name: my-skill
  description: One-sentence trigger + a concrete hook so future-me finds it.
  ---
  ```

- Body is a self-contained reference, top-to-bottom readable on first encounter, scannable thereafter.

- Optional supporting material goes in subdirectories (`references/`, `examples/`, `assets/`). Keep it lean — anything load-bearing belongs inline.

## License

MIT — see [LICENSE](./LICENSE).
