# 02 — MikroTik & Edge Fleet Automation (Ansible + GitOps)

Production patterns for managing **80+ branch MikroTik / Keenetic routers** and central CHR gateways through `Git → Semaphore (Ansible) → RouterOS CLI`:

* **Secret-Safe Git Backups (`mask_export.py`):** RouterOS `.rsc` exports can contain PPP/WireGuard/IPsec secrets, script credentials, and SNMP community strings (and wrap long lines with `\`). `mask_export.py` unfolds line continuations, redacts all secret values to `"***"`, masks `/snmp community` names, and exits with code `2` if anything secret-like remains unmasked — **blocking the Git commit before secrets ever enter history**. Full encrypted/unmasked `.backup` archives stay exclusively on the Ansible control host.
* **Staged Inventory (`inventory.example.ini`):** Separates `[test]` pilot stores, `[mikrotik]` fleet, and `[readonly]` stop-list nodes (`hosts: mikrotik:!readonly`) so mutating playbooks never touch fragile/frozen sites.
* **Self-Healing Nightly Check (`pingbi_selfheal.yml`):** Probes a critical SaaS endpoint (`bi.example.com`) from every router in read-only mode, dynamically groups only failing routers into `remediation_needed`, applies targeted DNS/route remediation strictly to that subset, re-verifies connectivity, and writes a per-host CSV report + Telegram digest.

## Key RouterOS + Ansible Pitfalls Solved

1. `community.routeros.command` returns `stdout` as a **list of strings** — always check `stdout[0]` or `join(' ')`, never `'x' in result.stdout`.
2. RouterOS CLI echoes commands in stdout — success checks must print explicit key=value markers (e.g., `BI_IP=...`) rather than grepping for `"FAIL"` or `"ERROR"`.
3. `print where ...` often returns empty over `network_cli` — use RouterOS-native `:if ([:len [find ...]] = 0)` for idempotency.

## Files

* [`inventory.example.ini`](inventory.example.ini) — Sanitized inventory structure with `[test]` and `[readonly]` safeguards.
* [`mask_export.py`](mask_export.py) — Pre-commit RouterOS `.rsc` secret redactor (stdlib only).
* [`pingbi_selfheal.yml`](pingbi_selfheal.yml) — Sanitized nightly probe → dynamic group → targeted remediation playbook.
