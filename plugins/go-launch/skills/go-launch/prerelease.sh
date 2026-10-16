#!/bin/sh
# Pre-release checks: format, tidy, vet, lint, build, test. Exit 1 on first
# failure. Template from the go-launch skill — adapt PKGS and the optional
# tool checks (golangci-lint, govulncheck, syft) to the project.
set -e

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

# Packages to check with gofmt/goimports — adjust to the project's top-level
# source dirs (excluding any generated/vendored code).
PKGS="."

pass() { echo "✓ $1"; }
fail() { echo "✗ $1"; echo "$2"; exit 1; }

echo "Checking gofmt..."
UNFORMATTED=$(gofmt -l $PKGS 2>/dev/null || true)
[ -n "$UNFORMATTED" ] && fail "gofmt" "The following files need formatting:\n$UNFORMATTED"
pass "gofmt"

if command -v goimports >/dev/null 2>&1; then
  UNIMPORTED=$(goimports -l $PKGS 2>/dev/null || true)
  [ -n "$UNIMPORTED" ] && fail "goimports" "The following files need import formatting:\n$UNIMPORTED"
  pass "goimports"
else
  echo "ℹ goimports not installed — skipping (run: go install golang.org/x/tools/cmd/goimports@latest)"
fi

echo "Running go fix..."
go fix ./...
pass "go fix"

echo "Checking go mod tidy..."
cp go.mod go.mod.bak && cp go.sum go.sum.bak
go mod tidy
if ! diff -q go.mod go.mod.bak >/dev/null || ! diff -q go.sum go.sum.bak >/dev/null; then
  rm go.mod.bak go.sum.bak
  fail "go mod tidy" "go.mod or go.sum is out of date — run 'go mod tidy'"
fi
rm go.mod.bak go.sum.bak
pass "go mod tidy"

echo "Running go mod verify..."
go mod verify
pass "go mod verify"

echo "Checking for local-path replace directives..."
LOCAL_REPLACE=$(awk '/^replace/{found=1} found && /=>/{if($NF ~ /^\.\.?\// || $NF ~ /^\//){print; found=0} else {found=0}}' go.mod || true)
[ -n "$LOCAL_REPLACE" ] && fail "local replace directive" "go.mod contains local-path replace directives:\n$LOCAL_REPLACE"
pass "no local-path replace directives"

echo "Running go vet..."
go vet ./...
pass "go vet"

if command -v golangci-lint >/dev/null 2>&1; then
  echo "Running golangci-lint..."
  golangci-lint run
  pass "golangci-lint"
else
  echo "ℹ golangci-lint not installed — skipping"
fi

echo "Checking for os.Exit / log.Fatal outside main.go..."
BADEXIT=$(find . -name "*.go" ! -name "*_test.go" ! -name "main.go" \
  | xargs grep -ln "os\.Exit\|log\.Fatal" 2>/dev/null || true)
[ -n "$BADEXIT" ] && fail "os.Exit/log.Fatal" "Found outside main.go in:\n$BADEXIT"
pass "no os.Exit / log.Fatal outside main"

if [ -d .github/workflows ]; then
  echo "Checking GitHub Actions pin hashes..."
  UNPINNED=$(grep -rn "uses:" .github/workflows/ \
    | grep -v "@[0-9a-f]\{40\}" || true)
  [ -n "$UNPINNED" ] && fail "unpinned actions" "Actions not pinned to commit SHA:\n$UNPINNED"
  pass "GitHub Actions pinned to commit SHAs"
fi

echo "Checking for hardcoded credentials..."
CREDS=$(find . -name "*.go" ! -name "*_test.go" \
  | xargs grep -En 'API_KEY\s*=\s*"[^"]+"|SECRET\s*=\s*"[A-Za-z0-9]{10,}"' 2>/dev/null || true)
[ -n "$CREDS" ] && fail "hardcoded credentials" "Possible credentials in:\n$CREDS"
pass "no hardcoded credentials"

echo "Building..."
go build ./...
pass "go build"

echo "Running tests..."
go test -race -count=1 ./...
pass "go test -race"

if command -v govulncheck >/dev/null 2>&1; then
  echo "Running govulncheck..."
  govulncheck ./...
  pass "govulncheck"
else
  echo "ℹ govulncheck not installed — skipping (run: go install golang.org/x/vuln/cmd/govulncheck@latest)"
fi

echo ""
echo "✓ All pre-release checks passed."
