#!/usr/bin/env python3
"""Deterministic support ticket classifier and Markdown KB matcher.

Designed for zero-hallucination first-line automation with Shadow Mode support:
  1. strip_quotes()   - ignores quoted operator messages to avoid reply loops.
  2. extract_phones() - normalizes customer phone numbers across formatting styles.
  3. triggers()       - detects domain keywords while filtering out non-target systems.
  4. kb_plan()        - matches exactly one KB article or escalates to a human agent.
"""
from __future__ import annotations

import re
from pathlib import Path
from typing import Dict, List, Optional, Tuple

TRIGGER_RE = re.compile(
    r"(?<![a-z])(bonus\w*|loyalty\w*|points?|app(?:lication)?|login|otp|sms\s*code)(?![a-z0-9_])",
    re.IGNORECASE,
)

# Messages about ERP/POS receipt sync belong to ERP support, not the loyalty app team.
NOT_OURS_RE = re.compile(
    r"(receipt\w*\s+(?:not\s+)?sync\w*|erp\s+database|pos\s+terminal\s+crash)",
    re.IGNORECASE,
)

PHONE_RUN_RE = re.compile(r"(?<!\d)\+?\d(?:[\s\-–—()]{0,3}\d)+")

KB_RULES: Dict[str, List[re.Pattern[str]]] = {
    "KB-01": [
        re.compile(r"(?:sms|otp|code|verification)\s+(?:not\s+arriving|missing|didn'?t\s+arrive)", re.I),
        re.compile(r"(?:cannot|can'?t|unable\s+to)\s+(?:log\s*in|sign\s*in|register)", re.I),
        re.compile(r"reset\s+(?:password|pin|access)", re.I),
    ],
    "KB-02": [
        re.compile(r"(?:app|application)\s+(?:crashes|won'?t\s+open|freezes|not\s+loading)", re.I),
        re.compile(r"(?:force\s+update|reinstall|outdated\s+version)", re.I),
    ],
    "KB-03": [
        re.compile(r"(?:change|update|transfer)\s+(?:phone\s+number|account\s+number)", re.I),
        re.compile(r"lost\s+access\s+to\s+old\s+(?:phone|number)", re.I),
    ],
}


def strip_quotes(text: str) -> str:
    """Remove standard chat quote lines ('> ...') before classification."""
    lines = [ln for ln in (text or "").splitlines() if not ln.lstrip().startswith(">")]
    return "\n".join(lines).strip()


def extract_phones(text: str) -> List[str]:
    """Extract normalized 10-11 digit phone numbers without splitting numeric runs."""
    out: List[str] = []
    for run in PHONE_RUN_RE.finditer(text or ""):
        digits = re.sub(r"\D", "", run.group(0))
        if len(digits) in (10, 11) and digits not in out:
            out.append(digits)
    return out


def triggers(text: str) -> List[str]:
    """Return matched trigger labels; empty list means ignore message."""
    clean = strip_quotes(text)
    if not clean or NOT_OURS_RE.search(clean):
        return []
    labels = sorted({m.group(1).lower() for m in TRIGGER_RE.finditer(clean)})
    if extract_phones(clean):
        labels.append("phone")
    return labels


def load_kb(kb_path: Path) -> Dict[str, Dict[str, str]]:
    """Parse structured Markdown KB entries keyed by KB-NN."""
    entries: Dict[str, Dict[str, str]] = {}
    current_id: Optional[str] = None
    quote_lines: List[str] = []

    for line in kb_path.read_text(encoding="utf-8").splitlines():
        header = re.match(r"^##\s+(KB-\d+)\s+[—–-]\s+(.+)$", line.strip())
        if header:
            if current_id:
                entries[current_id]["reply"] = "\n".join(quote_lines).strip()
            current_id = header.group(1)
            entries[current_id] = {"title": header.group(2).strip(), "auto_reply": "no", "reply": ""}
            quote_lines = []
            continue

        if not current_id:
            continue

        mode = re.match(r"^\*\*Auto-reply:\*\*\s*(yes|request_data|no)", line.strip(), re.I)
        if mode:
            entries[current_id]["auto_reply"] = mode.group(1).lower()
        elif line.lstrip().startswith(">"):
            quote_lines.append(line.lstrip()[1:].strip())

    if current_id:
        entries[current_id]["reply"] = "\n".join(quote_lines).strip()
    return entries


def kb_plan(text: str, kb: Dict[str, Dict[str, str]]) -> Tuple[str, Optional[str], str]:
    """Decide action for a ticket message.

    Returns:
        (action, kb_id, reply_text)
        action in {'ignore', 'auto_reply', 'request_data', 'escalate_human'}
    """
    clean = strip_quotes(text)
    if not clean or NOT_OURS_RE.search(clean):
        return ("ignore", None, "")

    if len(clean) > 700:
        return ("escalate_human", None, "")

    matched = [
        kb_id
        for kb_id, patterns in KB_RULES.items()
        if any(pat.search(clean) for pat in patterns)
    ]

    # Strict confidence gate: auto-act ONLY when exactly 1 article matches
    if len(matched) != 1:
        return ("escalate_human", None, "")

    kb_id = matched[0]
    entry = kb.get(kb_id, {})
    mode = entry.get("auto_reply", "no")

    if mode == "yes" and entry.get("reply"):
        return ("auto_reply", kb_id, entry["reply"])
    if mode == "request_data":
        if extract_phones(clean):
            return ("escalate_human", kb_id, "")
        return ("request_data", kb_id, entry.get("reply", "Please share the customer phone number."))
    return ("escalate_human", kb_id, "")
