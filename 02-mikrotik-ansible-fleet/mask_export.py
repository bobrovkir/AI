#!/usr/bin/env python3
"""Mask secrets in MikroTik RouterOS (.rsc) exports before committing to Git.

Usage:
    mask_export.py FILE

Exit codes:
    0 - File masked cleanly, safe to commit.
    2 - Secret-like values remain after masking; DO NOT commit to Git.

Why this exists:
    - RouterOS wraps long lines with '\\', which can split secrets across lines and
      defeat naive line-by-line regexes. This script unfolds continuations first.
    - Masks password/secret/private-key/passphrase/PSK fields (including escaped quotes
      inside RouterOS scripts) and /snmp community names (which act as v2 read secrets).
    - Full unmasked binary .backup archives remain strictly on the automation server.
"""
import re
import sys

KEYS = (
    r"password|secret|shared-secret|private-key|passphrase|pre-shared-key|"
    r"preshared-key|wpa-pre-shared-key|wpa2-pre-shared-key|"
    r"authentication-password|encryption-password|auth-key|psk"
)
VAL = r'(\\"(?:[^"\\]|\\.)*?\\"|"(?:[^"\\]|\\.)*"|[^\s"\\]+)'
KV = re.compile(r"(?<![\w.-])(" + KEYS + r")=" + VAL)
SNMP_NAME = re.compile(r"(?<![\w.-])name=" + VAL)
LEFT = re.compile(r'(?<![\w.-])(' + KEYS + r')=(?!"\*\*\*")\S')


def mask_file(path: str) -> int:
    with open(path, encoding="utf-8", errors="replace") as fh:
        text = fh.read()

    # Unfold RouterOS line continuations so multi-line secrets are caught cleanly
    text = re.sub(r"\\\r?\n[ \t]*", "", text)

    out = []
    current_section = ""
    remaining_secrets = 0

    for line in text.splitlines():
        if line.startswith("/"):
            current_section = line.strip()

        line = KV.sub(lambda m: m.group(1) + '="***"', line)
        if current_section.startswith("/snmp community"):
            line = SNMP_NAME.sub('name="***"', line)

        if LEFT.search(line):
            remaining_secrets += 1

        out.append(line)

    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out) + "\n")

    return 2 if remaining_secrets else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} FILE", file=sys.stderr)
        sys.exit(1)
    sys.exit(mask_file(sys.argv[1]))
