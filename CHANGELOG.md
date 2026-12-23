# Changelog

All notable changes to this repository, generated from [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/)
by [git-cliff](https://git-cliff.org). **Do not edit by hand.** Run `make changelog` (see `CONTRIBUTING.md`).

## 2026-12

- **docs(docs):** add the flight feeder rebuild runbook with a card swap
- **docs(docs):** add the chaos test runbook for rebuilding edge-w3
- **docs(docs):** tick step 11 pi health alerts
- **fix(ansible):** let rpi-health test alerts read the ntfy topic
- **feat(ansible):** send pi under-voltage, heat and throttle alerts to ntfy
- **docs(docs):** tick step 11 phone alerts and note the ntfy phone setup
- **fix(gitops):** let uptime kuma's ping monitors run
- **feat(gitops):** add uptime kuma on edge-cp1 for tier 1 probes
- **docs(docs):** tick step 10 after flux applied its first commit
- **feat(gitops):** add the monitoring namespace as flux's first change
- **feat(gitops):** bootstrap flux from the public repo with a cluster-only sops key
- **feat(ansible):** install k3s on the edge with a pinned release and lean kubelet limits
- **docs(docs):** tick step 9 after the pi-hole forward and failover test
- **feat(ansible):** add tier 0 dns and ntp on the edge behind the .53 vip
- **feat(ansible):** add the host baseline for the edge nodes
- **docs(docs):** record the first boot of all four edge nodes
- **feat(cloud-init):** render first-boot files per node from the addressing file
- **feat(netbox):** add the netbox intent playbook and the vip service names
- **feat(secrets):** add the sops rules, the vlan 90 addressing file and a canary secret
- **docs(docs):** record the flight feeder fix and plan its rebuild as code
- **docs(docs):** add the proxmox power-on-after-power-cut fix to the backlog
- **docs(docs):** note the bitwarden match setting to undo after the dns names
- **docs(docs):** tick the bitwarden setup
- **docs(docs):** add the christmas tree pis move to the backlog
- **docs(docs):** record the work network build and the wi-fi backlog
- **docs(docs):** set the work network deadline and queue the console move
- **docs(docs):** tick step 4 pr 6a and n-11 and log the drift outcomes
- **docs(docs):** tick step 4 pr 4 and the dns fix for the isolated networks
- **feat(scripts):** accept maker-pi4 as an sd-wipe-verify node name
- **docs(docs):** choose bitwarden as the password manager
- **docs(docs):** add the sd card image steps and record the flight feeder kit
- **docs(docs):** add the pi-hole hostname note and the flight feeder check-up
- **docs(docs):** add the pi-hole https certificate task
- **docs(docs):** add the secrets backup store task and the short-term backup rule
- **docs(docs):** plan the pi-hole blocklist overhaul and the home-iac repo rename
- **docs(docs):** add the pi-hole safety net step and the everything-as-code path
- **docs(docs):** plan static ips for the edge nodes and pi-hole dns as code
- **docs(docs):** add the work isolated network step and work boundary rule
- **docs(docs):** record the step 3 decisions
- **docs(docs):** record the step 2 drift check and repo guardrails
- **docs(docs):** record the udr reconcile and plan the next network steps
- **docs(docs):** record the edimax port map, power cabling and step 1b photos
- **docs(docs):** tick the step 0 and step 1 items done so far
- **docs(docs):** add the step 1 sd card logs, build photos and build log
- **fix(scripts):** retry the card eject and explain what to do if macos holds it
- **fix(scripts):** find sd cards in the built-in slot, which macos lists as internal
- **fix(scripts):** overwrite the free space f3write leaves unwritten on the card
- **feat(scripts):** add the sd card wipe and health-test script with wrong-disk guardrails
- **docs(docs):** add the edge cluster plan, network prerequisites and checklist
- **chore(repo):** add guardrails and the repository layout
