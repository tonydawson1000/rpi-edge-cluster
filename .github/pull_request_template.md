<!-- markdownlint-disable MD041 -- PR template; the git host supplies the title -->
<!--
PR title = the squash-merge commit on main. It must be a Conventional Commit, e.g.
  feat(ansible): add the chrony role
  fix(gitops)!: move the edge kustomizations to clusters/edge
See CONTRIBUTING.md for types and scopes.
-->

## What and why

<!-- One or two sentences. Link issues with "Refs: #123". -->

## Checklist

- [ ] PR title is a Conventional Commit; `!` added if consumers must act (breaking change)
- [ ] `make changelog` run and `CHANGELOG.md` committed
- [ ] `make lint` passes locally
- [ ] Public repo: no plaintext secrets, public IP or Cloudflare details; anything sensitive is under `secrets/` and SOPS-encrypted
- [ ] Runbooks/docs updated for any operational change
