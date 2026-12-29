# Created by Ahmed Ragab
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import samples


class SampleTests(unittest.TestCase):
    def test_a_long_list_keeps_what_a_check_reads(self):
        tokens = [{"address": "0x1"}, {"address": "0x2"}, {"address": "0x3"}]
        self.assertEqual(samples.shortened({"tokens": tokens}, set()), {"tokens": tokens[:1]})
        self.assertEqual(samples.shortened({"tokens": tokens}, {"tokens.1.address"}), {"tokens": tokens[:2]})

    def test_a_list_of_texts_that_a_check_searches_stays_whole(self):
        result = {"progress": ["signing", "submitted"], "features": ["a", "b"]}
        self.assertEqual(samples.shortened(result, {"progress"}), {"progress": ["signing", "submitted"], "features": ["a"]})


if __name__ == "__main__":
    unittest.main()
