# njreid/skills

Personal [Claude Code](https://docs.claude.com/en/docs/claude-code) skills,
packaged as a **plugin marketplace** so they can be added to any project with
two commands.

## Install

```
/plugin marketplace add njreid/skills
/plugin install zellij-cohort@njreid-skills
```

Then `/plugin` to browse, or `/plugin uninstall <name>@njreid-skills` to remove.
Adding the marketplace does not install anything — you pick per project, which
is the point of one-plugin-per-skill: a Rust/Datastar reference and a
multi-agent-ops playbook rarely belong on the same machine.

## What's here

| Plugin | For |
|---|---|
| **`zellij-cohort`** | Running a multi-agent fan-out in zellij — one tab per work package, a Controller that reviews and merges, and a CloneManager that keeps a pool of test machines alive. Bundles the spawn/message/status scripts. |
| **`datastar-rust-axum-maud`** | Building on Rust + Axum + Maud + Datastar + PicoCSS — templates, live validation, SSE, vendored assets, Cedar/CEL, and the traps in each layer. |
| **`amazon-5-customer-questions`** | Turn PRDs, briefs and research into a customer-centric framing using Amazon's 5 Customer Questions. |
| **`datastar-go`** | Build web UIs with Datastar and a Go backend over SSE: HTML handlers, data-* attributes, signals. |
| **`gdoc-push`** | Push a Markdown file to a Google Doc via Drive; the Doc ID round-trips through front matter so later pushes update in place. |
| **`go-launch`** | Build and release tooling for Go projects: Taskfile, goreleaser, tagged releases, Homebrew tap, pre-release checks. |
| **`njr-writing-style`** | Personal prose style rules for long-form writing: strategy docs, specs, memos, READMEs, PR descriptions. |
| **`picocss`** | Build web UIs with PicoCSS: semantic classless-first styling, theming, CSS variables, Sass, components. |

### zellij-cohort

Three parts, each earned rather than theorised — the references are written
from a single fan-out that ran ~13 packages across a pool that went 5 → 10 → 3
machines, and every rule in them cost something:

- **`SKILL.md`** — the zellij mechanics (spawn a tab, message one without
  stealing focus, status board, retire a tab), the Controller/CloneManager
  split, and the rules for reconciling parallel work back into a trunk.
- **`references/clonemanager.md`** — running the machine pool: deriving it from
  cloud tags instead of a maintained list, allocation hygiene, a triage matrix
  for the three ways a machine goes unreachable, disk policy for root vs a
  fixed-size `/tmp`, safe destructive sweeps, and sizing.
- **`references/verification-discipline.md`** — twelve checks that returned a
  confident wrong answer in one session, and the six habits that catch them.
  Worth reading even if you never touch zellij.

Bundled scripts (`scripts/`): `cohort-spawn.sh`, `cohort-msg.sh`,
`cohort-status.sh` are repo-agnostic; `clone-exec.sh` runs a command in a repo
on a remote machine over AWS SSM and takes its paths from environment
variables.

## Layout

```
.claude-plugin/marketplace.json     # the marketplace manifest
plugins/
  <plugin>/
    .claude-plugin/plugin.json      # the plugin manifest
    skills/<skill>/SKILL.md         # frontmatter (name, description) + body
    skills/<skill>/references/*.md  # loaded on demand, not up front
    scripts/                        # optional, exposed as ${CLAUDE_PLUGIN_ROOT}/scripts
```

## Using a skill without the plugin system

Every skill is still a plain directory, so you can cherry-pick:

```bash
cp -r plugins/zellij-cohort/skills/zellij-cohort ~/.claude/skills/
```

Note that a skill copied this way loses `${CLAUDE_PLUGIN_ROOT}`, so any
bundled scripts need copying too and the paths adjusting.

## Adding a skill

1. `plugins/<name>/.claude-plugin/plugin.json` — name, version, description,
   author, keywords.
2. `plugins/<name>/skills/<name>/SKILL.md` — frontmatter `name` and
   `description`. The description is what Claude matches against, so write it
   as *when to reach for this*, with trigger phrases, not as a title.
3. Add an entry to `.claude-plugin/marketplace.json` with
   `"source": "./plugins/<name>"`.

Keep `SKILL.md` short enough to be worth loading every time it triggers, and
push the long material into `references/` — those load only when the skill
decides it needs them.

## Licence

MIT — see `LICENSE`.
