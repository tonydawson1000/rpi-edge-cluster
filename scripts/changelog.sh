#!/usr/bin/env bash
# Regenerate CHANGELOG.md from the Conventional Commit history of the base branch,
# plus the pending PR title (which becomes the squash-merge commit on main).
#
# Usage:
#   scripts/changelog.sh                    # base branch only (no pending PR title)
#   scripts/changelog.sh "feat(x): thing"   # explicit pending title
#   CHECK=1 scripts/changelog.sh "<title>"  # CI: fail if CHANGELOG.md is out of date, don't write
#   BASE_REF=origin/main (default)          # branch whose history is the changelog
#
# Only base-branch history is used, so work-in-progress commits on feature branches never appear.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BASE_REF="${BASE_REF:-origin/main}"
TITLE="${1:-}"

command -v git-cliff >/dev/null || {
  echo "ERROR: git-cliff not installed (see CONTRIBUTING.md)" >&2
  exit 1
}

if [[ -z "$TITLE" ]]; then
  echo "NOTE: no pending PR title given (make changelog TITLE=\"<pr title>\"); generating from the base branch only." >&2
fi

# Generate from a temporary checkout of the base branch, so feature-branch WIP commits never appear.
# The pending PR title is added there as a real (throwaway, unsigned, never pushed) commit so it gets a
# real date. If the base branch doesn't exist yet (very first PR), start from an empty history.
tmp="$(mktemp)"
work="$(mktemp -d)"
cleanup() {
  git -C "$ROOT" worktree remove --force "$work/base" >/dev/null 2>&1 || true
  rm -rf "$tmp" "$work"
}
trap cleanup EXIT

if git rev-parse --verify --quiet "$BASE_REF^{commit}" >/dev/null; then
  git worktree add --quiet --detach "$work/base" "$BASE_REF"
else
  git init --quiet "$work/base"
fi

tmpcommit() {
  git -C "$work/base" -c commit.gpgsign=false -c user.name=changelog -c user.email=changelog@localhost \
    commit --quiet --allow-empty --no-verify -m "$1"
}
if ! git -C "$work/base" rev-parse --verify --quiet HEAD >/dev/null; then
  tmpcommit "chore(changelog): empty history" # skipped by cliff.toml; gives git-cliff a commit to walk
fi
[[ -n "$TITLE" ]] && tmpcommit "$TITLE"

# cat -s squeezes repeated blank lines (portable across BSD/GNU) so the output passes markdownlint.
git-cliff --config "$ROOT/cliff.toml" --repository "$work/base" 2>/dev/null | cat -s >"$tmp"

if [[ "${CHECK:-}" == "1" ]]; then
  if ! diff -u CHANGELOG.md "$tmp"; then
    echo >&2
    echo "CHANGELOG.md is out of date. Run: make changelog   (then commit it to this PR)" >&2
    exit 1
  fi
  echo "CHANGELOG.md is up to date."
else
  cp "$tmp" CHANGELOG.md
  echo "CHANGELOG.md regenerated (base: $BASE_REF${TITLE:+, pending: \"$TITLE\"})."
fi
