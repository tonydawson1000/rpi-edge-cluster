#!/usr/bin/env bash
# Git host settings as code: squash-merge only + `main` protection.
# This is a GIT HOST ADAPTER file: it holds the current host's API calls. When the host
# changes, replace this script's body and keep its name, usage and `make git-host-settings` target.
# Current host: GitHub (uses the `gh` CLI and .github/rulesets/main.json).
#
# Usage:
#   scripts/git-host-settings.sh            # read-only: show current settings and what would change
#   APPLY=1 scripts/git-host-settings.sh    # apply (needs repo admin; uses your host CLI login)
#   REPO=owner/name                       # override the repo (default: this checkout's GitHub repo)
#
# Apply the ruleset only AFTER main has its first commit and the PR checks have run once,
# otherwise the required status checks can't be selected/satisfied.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RULESET_FILE="$ROOT/.github/rulesets/main.json"
REPO="${REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"

echo "== Repository: $REPO"
echo "-- current merge settings"
gh api "repos/$REPO" --jq '{visibility, allow_squash_merge, allow_merge_commit, allow_rebase_merge,
  squash_merge_commit_title, squash_merge_commit_message, delete_branch_on_merge}'

RULESET_ID="$(gh api "repos/$REPO/rulesets" --jq '.[] | select(.name == "main") | .id' 2>/dev/null || true)"
if [[ -n "$RULESET_ID" ]]; then
  echo "-- ruleset 'main': exists (id $RULESET_ID)"
else
  echo "-- ruleset 'main': not present"
fi

cat <<'EOF'

Desired:
  merge methods      squash only (merge commits and rebase merges disabled)
  squash commit      title = PR title, message = blank
  branches           deleted automatically after merge
  ruleset 'main'     .github/rulesets/main.json (PR required, squash only, signed commits,
                     linear history, no force-push/deletion, checks "PR title" + "Changelog")
EOF

if [[ "${APPLY:-}" != "1" ]]; then
  echo
  echo "Read-only run. Re-run with APPLY=1 to apply."
  exit 0
fi

echo
echo "== Applying merge settings"
gh api --silent -X PATCH "repos/$REPO" \
  -F allow_squash_merge=true \
  -F allow_merge_commit=false \
  -F allow_rebase_merge=false \
  -f squash_merge_commit_title=PR_TITLE \
  -f squash_merge_commit_message=BLANK \
  -F delete_branch_on_merge=true

echo "== Applying ruleset 'main'"
if [[ -n "$RULESET_ID" ]]; then
  gh api --silent -X PUT "repos/$REPO/rulesets/$RULESET_ID" --input "$RULESET_FILE"
else
  gh api --silent -X POST "repos/$REPO/rulesets" --input "$RULESET_FILE"
fi
echo "Done."
