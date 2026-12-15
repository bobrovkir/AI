# AI Agent Operational Rules (Sanitized Production Template)

> Global safety and workflow instructions for AI coding agents (Claude Code / Codex) operating on multi-site hybrid infrastructure.

## 1. Core Principles

* **Read-Only First:** All initial investigation, auditing, and diagnostics must be strictly read-only. Never mutate production state without explicit user approval and a tested rollback plan.
* **No Secrets in Files or Chat:** Never write passwords, API tokens, private keys, or customer PII into repository files, logs, or chat messages. Inject credentials strictly via User/server environment variables (`$SEMAPHORE_API_TOKEN`, `$ZABBIX_API_TOKEN`, etc.).
* **Pre-Edit Sync:** Always run `git pull --rebase` before making local edits (operators or scheduled jobs may push reports/changes directly).
* **Explicit Push Confirmation:** Never run `git push` until the user reviews and approves the diff/summary.

## 2. Automation & Fleet Safety Rules

* **Production DB / Core Application Servers = Strictly Read-Only:** Agents may run read-only diagnostics (`SELECT`, plan cache inspection, event log parsing), generate scripts, and document findings. State changes on Tier-1 databases/application servers are executed manually by the human administrator.
* **`--check` Mode Warning:** `community.routeros.command` ignores Ansible check mode — every run is live. Do not treat `--check` as a dry-run on network devices.
* **Mandatory CLI `--limit`:** Host scoping must be passed via CLI arguments (`scripts/sem_run.sh <template_id> --limit <host>`), never via the Semaphore API `limit` JSON field. Verify target hosts in task output before execution proceeds.
* **Staged Rollout & Safe Mode:** Any router firewall, routing, or interface change requires:
  1. Exact command plan + rollback presented before execution.
  2. Pilot on the `[test]` group first (one host at a time).
  3. RouterOS Safe Mode (or `systemd-run` auto-rollback timer on Linux `nftables`) for connectivity-critical changes.
* **Protected `[readonly]` Stop-List:** Nodes in `[readonly]` are excluded from all mutating playbooks (`hosts: mikrotik:!readonly`).
* **Green Status != Success:** Always inspect `PLAY RECAP`, `unreachable`, and warnings like `No inventory was parsed` or `Could not match supplied host pattern`.

## 3. Change Journal & Knowledge Base

Every completed infrastructure change must be logged concisely in the repository journal (`docs/journal.md`) using the format:
**What · Why · How** (commits, job IDs, docs) **· Result · Open Tails**.

* Do not load full multi-megabyte journals into agent context — append new entries at the top only.
* Keep durable operational facts in topic-specific `infra/` docs rather than buried in chat history.
