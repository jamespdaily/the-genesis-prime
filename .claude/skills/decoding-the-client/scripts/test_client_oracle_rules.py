"""The verdict rule of client_oracle.py: no exe, no emulator, system python, so it runs on every machine.

classify(hresult, bits_read, total_bits) is the whole rule: what the client's dispatcher does with a
reader's result (ReadMessageFrame 0x140331990, ReadConnectionMessages 0x1403321a0).
Run: python3 -I test_client_oracle_rules.py
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import client_oracle as co  # noqa: E402


class ClassifyTest(unittest.TestCase):
    def test_a_negative_hresult_is_refused_whatever_was_read(self):
        # The dispatcher fails a frame only on `result < 0` (fact record 0x140331990: 0x140331f3a jns);
        # vector.opcode.0xf1.body: "fail with 0x80070026 after 72 bits". The CPU returns the word unsigned.
        rows = [
            (0x80070026, 72, 72),
            (0x80070026, 0, 0),
            (0x80070026, 10, 80),
            (0x80004005, 5, 80),
            (0xFFFFFFFF, 0, 8),
        ]
        for hresult, read, total in rows:
            with self.subTest(hresult=hex(hresult), read=read, total=total):
                self.assertTrue(hresult & 0x80000000, "the row must be a negative word")
                self.assertEqual(
                    co.classify(hresult, read, total),
                    {"result": "REFUSED", "hresult": hresult, "bits_read": read, "total_bits": total},
                )
        # a word with bit 31 clear is not refused
        self.assertEqual(co.classify(0x00000001, 80, 80)["result"], "ACCEPTED whole")

    def test_a_body_read_to_its_last_byte_is_accepted_whole_and_its_padding_is_counted(self):
        # The stream closes a part-read byte after the frame (fact record 0x1403321a0); the saved record
        # says 74 bits in 10 bytes (vector.opcode.0xf1.body); 0x36A reads 5 of 8 bits (disconnect reason).
        rows = [((80, 80), 0), ((74, 80), 6), ((73, 80), 7), ((0, 0), 0), ((5, 8), 3)]
        for (read, total), padding in rows:
            with self.subTest(read=read, total=total):
                result = co.classify(0, read, total)
                self.assertEqual(result["result"], "ACCEPTED whole")
                self.assertEqual(result["padding_bits"], padding)
                self.assertEqual((result["bits_read"], result["total_bits"]), (read, total))

    def test_a_body_with_a_whole_byte_or_more_unread_is_accepted_with_the_unread_bits_counted(self):
        # Fairly sure (decompile, no instruction check): the dispatcher does not skip unread bytes after a
        # reader succeeds (fact record 0x140331990), so the next frame starts at the leftover byte
        # (fact record 0x1403321a0). That is why the gate is "8 or more unread bits".
        for (read, total), unread in [((72, 80), 8), ((70, 88), 18), ((0, 8), 8), ((0, 16), 16)]:
            with self.subTest(read=read, total=total):
                result = co.classify(0, read, total)
                self.assertEqual(result["result"], "ACCEPTED with unread bits")
                self.assertEqual(result["unread_bits"], unread)
                self.assertEqual((result["bits_read"], result["total_bits"]), (read, total))
        # the property: whole exactly when fewer than 8 bits are unread
        for total in range(8, 65, 8):
            for read in range(total + 1):
                with self.subTest(read=read, total=total):
                    whole = co.classify(0, read, total)["result"] == "ACCEPTED whole"
                    self.assertEqual(whole, total - read < 8)

    def test_bits_read_past_the_body_with_a_good_result_crash_the_tool(self):
        # The client's stream refuses a read past its end (0x80070026, vector.opcode.0xf1.body), so this input
        # means the tool's own count is wrong; anything not actionable crashes (CLAUDE.md).
        with self.assertRaises(ValueError):
            co.classify(0, 81, 80)


if __name__ == "__main__":
    unittest.main(verbosity=2)
