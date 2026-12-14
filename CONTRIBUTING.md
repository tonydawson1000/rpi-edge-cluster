# Contributing

How changes get to `main`. This is a **public** repository: read [Secrets](#secrets-public-repo) before your first commit.
The workflow works from macOS, Linux and Windows (WSL2).

## One-time setup

1. Tools: `pre-commit`, `git-cliff`, `sops`, `age`, and optionally the `gh` CLI
   (macOS: `brew install pre-commit git-cliff sops age gh`).
2. Git identity: commit as your GitHub **noreply** address (`<id>+<user>@users.noreply.github.com`), never a personal email.
3. Signed commits: SSH signing (`gpg.format=ssh`, `commit.gpgsign=true`), with the public key registered on GitHub as a
   **signing** key. `main` rejects unsigned commits.
4. In the repo: `make hooks`. This installs the `pre-commit` and `commit-msg` hooks.

## The flow

```bash
git switch -c feat/chrony-role                               # <type>/<short-desc>
# ...change, commit as often as you like (each commit message is checked)...
git commit -m "feat(ansible): add the chrony role"

make lint                                                    # same gates as the hooks, all files
make changelog TITLE="feat(ansible): add the chrony role"
git commit -am "chore(changelog): update"                    # changelog commits are excluded from the changelog
git push -u origin HEAD
# Open a pull request (web UI or `gh pr create`), titled exactly as TITLE above.
```

After the PR checks pass, **squash merge**. The PR title becomes the one commit on `main`, and the branch is deleted.
If you edit the PR title later, run `make changelog TITLE="<new title>"` again and push.

## Commit and PR title format

```text
<type>(<scope>)[!]: <lowercase imperative subject>

[optional body: why]

[optional footers]
BREAKING CHANGE: <what people must do>
Refs: #123
```

### Types

| Type | Use for |
|---|---|
| `feat` | New capability: a role, a Flux app, a Makefile target, a skill |
| `fix` | Corrects wrong behaviour |
| `perf` | Faster or lighter without changing behaviour |
| `refactor` | Restructure with no behaviour change |
| `docs` | Documentation only |
| `test` | Tests and checks only |
| `build` | Tooling and build: pre-commit hooks, lock files, tool pins |
| `ci` | Pull-request checks on the git host |
| `chore` | Maintenance that fits nowhere else |
| `revert` | Reverting an earlier commit |

### Scopes (required)

| Scope | Area |
|---|---|
| `netbox` | `netbox/`: inventory as code |
| `cloud-init` | `cloud-init/`: first-boot templates |
| `ansible` | `ansible/`: host baseline, Tier 0, k3s |
| `gitops` | `gitops/`: Flux manifests |
| `secrets` | `.sops.yaml` and SOPS-encrypted files under `*/secrets/` |
| `scripts` | `scripts/`, `Makefile` |
| `docs` | Documentation: README, checklists, runbooks |
| `claude` | `CLAUDE.md` files, `.claude/` skills, agents, settings |
| `repo` | Repository-wide files: `.gitignore`, `.gitattributes`, pre-commit config |
| `ci` | Git host adapter files (`.github/`, `scripts/git-host-settings.sh`) |
| `deps` | Collection, chart, image and tool version bumps |
| `changelog` | Changelog regeneration (excluded from the changelog itself) |

Adding a type or scope means updating `.pre-commit-config.yaml`, `.github/workflows/pr-checks.yml` and this page together.

### Breaking changes

Add `!` after the scope (and optionally a `BREAKING CHANGE:` footer) when someone must act. In this repo that means
the change needs a node reflash, a cluster rebuild, a new age key, or a manual step outside git.

## Secrets (public repo)

- Anything sensitive lives in a file under a `secrets/` directory (for example `gitops/secrets/`, `ansible/secrets/`)
  and is encrypted **before** it is committed: `sops --encrypt --in-place <file>`. `.sops.yaml` picks the age
  recipient and which keys are encrypted; the `sops-encryption` hook refuses plaintext files there.
- Never commit, even encrypted: the age **private** key, SSH private keys, kubeconfigs.
- Keep the static public IP and Cloudflare details out of plaintext: they go in encrypted files only.
- Flux pulls this repository over anonymous HTTPS: there is no deploy key, and none should be added.
- Backstops: gitleaks (pre-commit), and GitHub secret scanning with push protection.

## What `main` enforces

The settings are code (`.github/rulesets/main.json`, `scripts/git-host-settings.sh`), applied with
`make git-host-settings APPLY=1`.

| Rule | Effect |
|---|---|
| Pull request required, squash merge only | No direct pushes; one commit per PR |
| Required checks: **PR title**, **Changelog** | Conventional title, and `CHANGELOG.md` already includes it |
| Signed commits | Unsigned commits are rejected on `main` |
| Linear history, no force push, no deletion | History can't be rewritten |
| No bypass | Applies to admins too |

## Never

- `git commit --no-verify`, `--no-gpg-sign`, or force-pushing a shared branch
- Editing `CHANGELOG.md` by hand
- Committing plaintext secrets, the age private key, kubeconfigs, or the public IP
