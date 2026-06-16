import tempfile
import unittest
from pathlib import Path

from gen_vectors import generate_cases


class TestGenVectors(unittest.TestCase):
    def test_generate_basic_cases_writes_expected_vector_set(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            case_names = generate_cases(Path(tmpdir), cases="basic", seed=7)

            self.assertEqual(case_names, ["case_000_zero_8x8", "case_001_checker_9x7"])
            for case_name in case_names:
                for suffix in ("meta.txt", "input.hex", "ll_exp.hex", "lh_exp.hex", "hl_exp.hex", "hh_exp.hex"):
                    self.assertTrue((Path(tmpdir) / f"{case_name}_{suffix}").exists())

            meta = (Path(tmpdir) / "case_001_checker_9x7_meta.txt").read_text()
            self.assertIn("WIDTH=9\n", meta)
            self.assertIn("HEIGHT=7\n", meta)
            self.assertIn("LL_HEIGHT=4\n", meta)
            self.assertIn("LL_WIDTH=5\n", meta)
            self.assertIn("HH_HEIGHT=3\n", meta)
            self.assertIn("HH_WIDTH=4\n", meta)


if __name__ == "__main__":
    unittest.main()
