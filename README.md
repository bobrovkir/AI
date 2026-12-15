# AI-Augmented Infrastructure & Automation Showcase

🌐 **[Русская версия / Russian Overview](README.ru.md)**

**Author:** Kirill Bobrov — Lead Infrastructure & AI-Automation Engineer  
**Certifications:** MikroTik MTCNA · MTCSE · MTCRE · MTCTCE (2024) | ITIL Basics (2021)  
**Focus:** Multi-site infrastructure (150+ distributed sites, 1,000+ users), hybrid virtualization, network & endpoint automation, and **safe AI-agent operations in production**.

> [!NOTE]
> All code, configs, domains, IP addresses, and operational patterns in this repository are **sanitized production templates** derived from real multi-organization infrastructure engineering. All identifiers use RFC 5737 / RFC 1918 placeholders and environment-only credentials.

---

## Architecture Overview

How AI coding agents (Claude Code, Codex) safely assist a sole infrastructure lead in operating ~80+ branch networks, hybrid virtualization clusters, Windows/Linux servers, and business-critical databases:

```mermaid
flowchart LR
    Agent["AI Agents<br/>(Claude Code / Codex)"] -->|"Read-only pre-checks<br/>& strict guardrails"| Git["Git Repo<br/>(Runbooks + IaC)"]
    Git -->|"SSH / Deploy Key"| Orch["Automation Control Plane<br/>(Semaphore + Ansible)"]
    Orch -->|"CLI --limit + Safe Mode"| Net["Edge Fleet<br/>(80+ MikroTik / pfSense)"]
    Orch -->|"WinRM / SSH"| Srv["Servers & DBs<br/>(Proxmox / Windows / Linux / SQL)"]
    RMM["Tactical RMM + MeshCentral"] -->|"Endpoint Policies"| PC["Branch Workstations"]
    Net & Srv & PC -->|"Metrics & Watchdogs"| Mon["Zabbix 8.0 + Grafana<br/>+ Telegram Alerts"]
```

---

## Key Verified Outcomes

| Domain | Pattern / Implementation | Measurable Impact |
|---|---|---|
| **AI-Ops Safety** | Read-only pre-flight, `--limit` CLI wrapper, `[readonly]` stop-lists, pre-commit secret masker | Zero unreviewed fleet-wide pushes; safe Git history for router configs |
| **Network Fleet** | 22 scheduled jobs: 3h SSH/security audits, nightly self-healing routing, 8-point daily compliance | Eliminated empty-password RouterOS gaps; automated backups & recovery |
| **Support Triage** | Deterministic KB engine + Shadow Mode (`python` + 137 unit tests, zero LLM hallucinations) | Median first-response time cut from **86s → 15s** across 5,182+ analyzed tickets |
| **Storage & SQL** | Plan-cache diagnostics (`CROSS APPLY` pattern) & 16-worker PowerShell media compressor | Target query **~6,000x faster**; **983 GB → 156 GB (-84%)** across 927k images |
| **Edge Security** | `nftables` egress/ingress filtering, `fail2ban` 4xx scanner rules, IP-based Let's Encrypt, auto-rollback | Zero false-positive tester bans; automated 5-min integrity alerts |

---

## Repository Contents

| Module | What's Inside | Key Technologies |
|---|---|---|
| [`01-ai-ops-guardrails/`](01-ai-ops-guardrails/README.md) | Agent operational rules template (`AGENTS.template.md`) + Semaphore CLI `--limit` safety wrapper (`sem_run.sh`) | AI Ops, Ansible, Semaphore API, Bash, Python |
| [`02-mikrotik-ansible-fleet/`](02-mikrotik-ansible-fleet/README.md) | RouterOS `.rsc` secret-masking gate (`mask_export.py`), inventory with `[test]`/`[readonly]` groups, self-healing playbook (`pingbi_selfheal.yml`) | MikroTik RouterOS, Ansible, Python |
| [`03-support-kb-automation/`](03-support-kb-automation/README.md) | Deterministic rule engine (`kb_rules.py`) + Markdown KB loader (`kb.example.md`) + unit test suite (`test_kb_rules.py`) | Python, systemd, Shadow Mode, TDD |
| [`04-sql-perf-and-storage/`](04-sql-perf-and-storage/README.md) | Read-only MS SQL query-plan & IO probe (`sql_plan_probe.ps1`) + multi-worker image optimizer (`parallel_image_compress.ps1`) | MS SQL Server, PowerShell, Storage Ops |
| [`05-linux-edge-security/`](05-linux-edge-security/README.md) | Public VM hardening with 3-min `systemd-run` firewall rollback (`vm_hardening.sh`) + strict 4xx `fail2ban` filter (`nginx-scanner.conf`) | Linux, nftables, fail2ban, Nginx, SSH |

---

## Contact

* **Email:** `bobrovkirdon@gmail.com`
* **Focus Roles:** Lead Infrastructure Engineer · Senior Systems Engineer · IT Automation & AI-Ops Engineer (Remote / B2B)
