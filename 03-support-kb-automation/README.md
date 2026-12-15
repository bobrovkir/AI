# 03 — Deterministic First-Line Support Automation (Zero Hallucinations)

Architecture and clean reference implementation of a production CRM Open-Lines triage & auto-reply daemon (`systemd` + Python, 15s polling, `/health` endpoint, JSONL decision audit).

## Why Deterministic Rules + Markdown KB Instead of Blind LLM Replies?

In retail store support (loyalty app login, password resets, client-side app crashes), sending an unverified LLM response to customers creates compliance and operational risks. Instead:

1. **Human-Readable Markdown Knowledge Base (`kb.example.md`):** Non-technical support leads edit responses directly in Git Markdown. Each entry explicitly declares `auto_reply: yes | request_data | no`.
2. **Strict Confidence Gate (`kb_rules.py`):**
   * Strips quoted operator replies so a user quoting yesterday's answer does not trigger a duplicate auto-reply loop.
   * Rejects out-of-scope domains (e.g., ERP receipt sync issues mentioning "points/bonus" are routed straight to humans, never auto-answered).
   * Auto-replies **only** when **exactly 1 KB article matches**; ambiguous (0 or 2+) matches escalate to a human engineer via Telegram.
3. **Shadow Mode Rollout:** Before enabling customer-facing replies, the service ran in shadow mode — logging `"would reply with KB-01"` to operators in Telegram and JSONL for 1 week against historical tickets (5,182+ analyzed sessions / 104k messages).
4. **Measured Result:** Cut median first-response time from **86s to 15s** while keeping false auto-replies near zero.

## Files

* [`kb_rules.py`](kb_rules.py) — Deterministic classifier, quote stripper, phone normalizer, and Markdown KB parser.
* [`kb.example.md`](kb.example.md) — Example structured Knowledge Base parsed at runtime.
* [`test_kb_rules.py`](test_kb_rules.py) — Automated `unittest` suite verifying matching, exclusions, and KB integrity.
