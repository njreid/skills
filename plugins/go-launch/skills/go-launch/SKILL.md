---
name: go-launch
description: Use when setting up or reviewing build/release tooling for a Go project — adding a Taskfile, wiring goreleaser, cutting a tagged release, publishing to a Homebrew tap, or asked to add pre-release checks ("prerelease", "release checklist", "go mod tidy check", "pin GitHub Actions to SHAs").
---

# go-launch

## Overview

A Go project's build/release tooling has two distinct concerns that get conflated if
you're not careful: **prerelease** (local, fast-failing correctness checks — nothing
here should ever reach CI) and **release** (the actual tag, build, and publish). Keep
them as separate Task targets. This pattern is proven in twilcli's `Taskfile.yml` +
`scripts/prerelease.sh`.

## Task layout

```
task build        # go build
task test          # go test ./...
task install        # build + install to ~/bin, warn if not on PATH
task prerelease     # ./scripts/prerelease.sh — see below
task release         # tag + push (CI runs goreleaser), or `goreleaser release --clean` locally
```

Make `release` depend on `prerelease` — a release should never skip the checks:

```yaml
release:
  deps: [prerelease]
  cmds:
    - git tag -a {{.VERSION}} -m "Release {{.VERSION}}"
    - git push origin {{.VERSION}}
```

## prerelease.sh

A single shell script, run locally before every tag, that fails fast on the first
broken check (`set -e`, one `pass`/`fail` helper each). Order matters: cheap/fast
checks first, `go build`/`go test` last. Copy [prerelease.sh](prerelease.sh) and adapt
the package globs and optional-tool checks to the project. Checks, in order:

1. `gofmt -l` — no unformatted files
2. `goimports -l` (skip with a notice if not installed)
3. `go fix ./...`
4. `go mod tidy` — diff `go.mod`/`go.sum` before/after; fail if either changed
5. `go mod verify`
6. No local-path `replace` directives in `go.mod` (`=> ../foo` or `=> /foo`)
7. `go vet ./...`
8. `golangci-lint run` (skip with a notice if not installed / no config)
9. No `os.Exit`/`log.Fatal` outside `main.go` — library and UI code should return
   errors, not exit the process; only the entrypoint decides that
10. GitHub Actions in `.github/workflows/` pinned to commit SHAs, not tags
    (`grep -rn "uses:" .github/workflows/ | grep -v "@[0-9a-f]\{40\}"`)
11. No hardcoded credentials (grep for suspicious literal assignments)
12. `go build ./...`
13. `go test -race -count=1 ./...`
14. Optional: `govulncheck ./...`, SBOM via `syft` — run if installed, skip with a
    notice otherwise; never fail the script for a missing optional tool

## Pinning GitHub Actions to commit SHAs

Tags are mutable; a compromised action publisher can move a tag to malicious code
without you noticing. Resolve once, pin the SHA, keep the version as a trailing
comment so it's still human-readable:

```bash
gh api repos/actions/checkout/git/refs/tags/v4 --jq '.object.sha'
```

```yaml
- uses: actions/checkout@<sha>   # v4
```

## goreleaser

- `builds:` — one entry per binary, `goos`/`goarch` matrix as needed
- `archives:` — tar.gz (zip for windows), checksums via `checksum:`
- `release.github.owner/name` — target repo for the GitHub Release. Defaults to the
  current repo, but can point elsewhere (e.g. a public tap repo) if the source repo
  is private — see "publishing from a private source repo" below
- `brews:` — pushes a Homebrew formula to a tap repo (`repository.owner`/`name`);
  `homepage`, `description`, `install`, `test` blocks are formula boilerplate

Trigger from CI on tag push (`on.push.tags: ['v*']`), with actions pinned per above:
checkout (`fetch-depth: 0`, goreleaser needs full history for changelogs), setup-go,
`goreleaser/goreleaser-action`.

## Publishing from a private source repo

If the source repo is private but you still want `brew install` to work, don't rely on
the default `GITHUB_TOKEN` (scoped only to the repo the workflow runs in). Instead:

1. Point `release.github` at the public tap repo instead of the source repo, so the
   GitHub Release (with binaries) lives there, not on the private source.
2. Use a PAT with write access to the tap repo for **both** `GITHUB_TOKEN` and
   `HOMEBREW_TAP_GITHUB_TOKEN` in the release workflow's env — the default token can't
   reach a different repo.
3. Give the tap repo a short README noting the source isn't public, since it now also
   holds the release binaries, not just the formula.

## install task

```yaml
install:
  deps: [build]
  cmds:
    - mkdir -p {{.HOME}}/bin
    - cp {{.BIN}} {{.HOME}}/bin/{{.BIN}}
    - |
      case ":$PATH:" in
        *":{{.HOME}}/bin:"*) ;;
        *) echo "warning: {{.HOME}}/bin is not in your PATH" >&2 ;;
      esac
```
