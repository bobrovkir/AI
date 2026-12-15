# 01 — AI-Ops Guardrails & Safe Automation Control Plane

When using AI coding agents (Claude Code, Codex) on live production infrastructure across ~80+ branch routers and Windows/Linux servers, **safety engineering matters more than prompt cleverness**.

This module demonstrates the guardrails used to eliminate destructive AI or operator mistakes:

1. **Read-Only by Default (`AGENTS.template.md`):** AI agents perform diagnostics and plan generation in read-only mode first; any state-changing Ansible/script execution requires explicit human approval.
2. **Checking `--check` Reality:** Standard `community.routeros.command` ignores Ansible `--check` mode (dry-run actually executes commands on routers). Our rules explicitly forbid relying on `--check` for network CLI tasks.
3. **CLI `--limit` Safety Wrapper (`sem_run.sh`):** Passing `limit` in the Semaphore REST API payload does not reliably restrict hosts in all configurations. `sem_run.sh` passes `--limit` strictly via CLI arguments, restores the template's original arguments in a `finally` block, and prints `PLAY RECAP` failures clearly.
4. **Stop-Lists & Safe Mode:** Critical/fragile nodes sit in an `[readonly]` inventory group (`hosts: mikrotik:!readonly`), and firewall/routing changes require RouterOS Safe Mode + staged pilot (`[test]` group) before fleet rollout.
5. **Secret Hygiene:** Zero tokens or private keys in Git or AI chat contexts; credentials are injected exclusively via environment variables and server-side key stores.

## Files

* [`AGENTS.template.md`](AGENTS.template.md) — Production safety ruleset template for AI coding agents.
* [`sem_run.sh`](sem_run.sh) — Safe Semaphore API task launcher with guaranteed argument rollback and host verification.
