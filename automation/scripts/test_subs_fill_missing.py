"""Regression tests for subs-fill-missing.is_sfx.

Run: python3 -m unittest automation/scripts/test_subs_fill_missing.py -v
"""
import importlib.util
import sys
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("subs-fill-missing.py")
SPEC = importlib.util.spec_from_file_location("subs_fill_missing", SCRIPT)
assert SPEC and SPEC.loader
fill = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = fill
SPEC.loader.exec_module(fill)


class IsSfxTest(unittest.TestCase):
    def test_plain_dialogue_is_not_a_sound_effect(self):
        # The repair tool exists to translate English-only dialogue; these lines are dialogue.
        for line in [
            "I love you",
            "Where are we going?",
            "Previously on American Dad!",
            "Yeah!",
            "No, stop!",
            "Hello.",
        ]:
            with self.subTest(line=line):
                self.assertFalse(fill.is_sfx([line]), line)

    def test_bracketed_and_musical_notes_are_sound_effects(self):
        for line in ["[door slams]", "(sighs)", "♪ ♪", "♪ [music] ♪", "***", "- [gunshot]"]:
            with self.subTest(line=line):
                self.assertTrue(fill.is_sfx([line]), line)

    def test_empty_is_a_sound_effect(self):
        self.assertTrue(fill.is_sfx([""]))
        self.assertTrue(fill.is_sfx(["   "]))

    def test_mixed_dialogue_with_sfx_stays_dialogue(self):
        self.assertFalse(fill.is_sfx(["I love you [laughs]"]))
        self.assertFalse(fill.is_sfx(["♪ I love you ♪"]))
        self.assertFalse(fill.is_sfx(["I love you", "(sighs)"]))

    def test_multiline_sfx_only(self):
        self.assertTrue(fill.is_sfx(["[door slams]", "(sighs)"]))

    def test_missing_cue_filter_keeps_dialogue(self):
        blocks = [
            {"index": "1", "timing": "00:00:01,000 --> 00:00:02,000", "lines": ["[door slams]"]},
            {"index": "2", "timing": "00:00:03,000 --> 00:00:04,000", "lines": ["Where are we going?"]},
            {"index": "3", "timing": "00:00:05,000 --> 00:00:06,000", "lines": ["你去哪儿？", "Where are we going?"]},
        ]
        missing = [b for b in blocks if not fill.has_cjk(b["lines"]) and b["lines"] and not fill.is_sfx(b["lines"])]
        self.assertEqual([b["index"] for b in missing], ["2"])


if __name__ == "__main__":
    unittest.main()
