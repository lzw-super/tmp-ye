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

    def test_generate_cdf97_cases_writes_fixed_point_vector_set(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            case_names = generate_cases(Path(tmpdir), cases="cdf97", seed=7)

            self.assertEqual(
                case_names,
                [
                    "case_000_dwt97_zero_8x8",
                    "case_001_dwt97_checker_9x7",
                    "case_002_dwt97_random_8x8",
                    "case_003_dwt97_ramp_17x15",
                ],
            )
            meta = (Path(tmpdir) / "case_002_dwt97_random_8x8_meta.txt").read_text()
            self.assertIn("WAVELET=CDF97_FIXED\n", meta)
            self.assertIn("COEF_FRAC=14\n", meta)
            self.assertIn("WORK_W=16\n", meta)
            self.assertTrue((Path(tmpdir) / "case_003_dwt97_ramp_17x15_hh_exp.hex").exists())


if __name__ == "__main__":
    unittest.main()
