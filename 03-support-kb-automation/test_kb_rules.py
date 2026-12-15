#!/usr/bin/env python3
"""Unit tests for deterministic support KB classification."""
import unittest
from pathlib import Path

from kb_rules import extract_phones, kb_plan, load_kb, strip_quotes, triggers

KB_PATH = Path(__file__).parent / "kb.example.md"


class TestKbRules(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kb = load_kb(KB_PATH)

    def test_kb_loaded(self) -> None:
        self.assertIn("KB-01", self.kb)
        self.assertEqual(self.kb["KB-01"]["auto_reply"], "yes")
        self.assertTrue(self.kb["KB-01"]["reply"])

    def test_strip_quotes_prevents_loop(self) -> None:
        quoted = "> Please ask the customer to verify cellular signal...\n"
        self.assertEqual(strip_quotes(quoted), "")
        self.assertEqual(triggers(quoted), [])

    def test_not_ours_exclusion(self) -> None:
        msg = "Bonus points missing because receipt sync failed in ERP database"
        self.assertEqual(triggers(msg), [])
        action, kb_id, _ = kb_plan(msg, self.kb)
        self.assertEqual(action, "ignore")
        self.assertIsNone(kb_id)

    def test_single_match_auto_reply(self) -> None:
        msg = "Customer cannot log in to the loyalty app, SMS code not arriving"
        action, kb_id, reply = kb_plan(msg, self.kb)
        self.assertEqual(action, "auto_reply")
        self.assertEqual(kb_id, "KB-01")
        self.assertIn("verification code", reply)

    def test_request_data_when_phone_missing(self) -> None:
        msg = "Customer wants to change phone number on their loyalty account"
        action, kb_id, _ = kb_plan(msg, self.kb)
        self.assertEqual(action, "request_data")
        self.assertEqual(kb_id, "KB-03")

    def test_escalate_when_phone_already_provided(self) -> None:
        msg = "Change phone number for loyalty account, old +1 555 234 5678"
        self.assertEqual(extract_phones(msg), ["15552345678"])
        action, kb_id, _ = kb_plan(msg, self.kb)
        self.assertEqual(action, "escalate_human")
        self.assertEqual(kb_id, "KB-03")

    def test_ambiguous_multi_match_escalates(self) -> None:
        msg = "App crashes on startup and verification code not arriving"
        action, kb_id, _ = kb_plan(msg, self.kb)
        self.assertEqual(action, "escalate_human")
        self.assertIsNone(kb_id)


if __name__ == "__main__":
    unittest.main()
