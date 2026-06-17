import tempfile
import unittest
from pathlib import Path

from dwt97_model import (
    DWT97_COEFS_Q14,
    COEF_FRAC,
    dwt97_forward_1d_fixed,
    dwt97_forward_2d_fixed,
    signed_round_shift,
    write_case_vectors97,
)


class TestDwt97Model(unittest.TestCase):
    def test_q14_coefficients_are_fixed(self):
        self.assertEqual(COEF_FRAC, 14)
        self.assertEqual(
            DWT97_COEFS_Q14,
            {
                "ALPHA": -25987,
                "BETA": -868,
                "GAMMA": 14466,
                "DELTA": 7266,
                "K": 18835,
                "K_INV": 14252,
            },
        )

    def test_signed_round_shift_handles_negative_products(self):
        self.assertEqual(signed_round_shift(8192, 14), 1)
        self.assertEqual(signed_round_shift(-8192, 14), -1)
        self.assertEqual(signed_round_shift(-4096, 14), 0)
        self.assertEqual(signed_round_shift(-24576, 14), -2)

    def test_forward_1d_matches_fixed_point_examples(self):
        self.assertEqual(dwt97_forward_1d_fixed([4, 8, 6, 10]), ([9, 11], [3, 3]))
        self.assertEqual(dwt97_forward_1d_fixed([0, 255, 1, 254, 2]), ([179, 179, 182], [179, 178]))
        self.assertEqual(dwt97_forward_1d_fixed([5]), ([6], []))
        self.assertEqual(dwt97_forward_1d_fixed([-3, 7, -11, 15]), ([3, 0], [9, 21]))

    def test_forward_2d_matches_fixed_point_examples(self):
        self.assertEqual(
            dwt97_forward_2d_fixed([[1, 2], [3, 4]]),
            {"LL": [[7]], "LH": [[3]], "HL": [[1]], "HH": [[0]]},
        )
        self.assertEqual(
            dwt97_forward_2d_fixed([[0, 1, 2], [3, 4, 5]]),
            {"LL": [[2, 7]], "LH": [[3, 4]], "HL": [[0]], "HH": [[0]]},
        )

    def test_write_case_vectors97_emits_meta_and_hex_files(self):
        image = [[1, 2], [3, 4]]

        with tempfile.TemporaryDirectory() as tmpdir:
            paths = write_case_vectors97(
                image=image,
                out_dir=Path(tmpdir),
                case_name="case_dwt97_unit",
                in_w=8,
                work_w=16,
            )

            self.assertEqual(set(paths), {"meta", "input", "LL", "LH", "HL", "HH"})
            meta_text = paths["meta"].read_text()
            self.assertIn("WAVELET=CDF97_FIXED\n", meta_text)
            self.assertIn("COEF_FRAC=14\n", meta_text)
            self.assertIn("ROUNDING=signed_round_to_nearest\n", meta_text)
            self.assertIn("WORK_W=16\n", meta_text)
            self.assertEqual(paths["input"].read_text().splitlines(), ["01", "02", "03", "04"])
            self.assertEqual(paths["LL"].read_text().splitlines(), ["0007"])
            self.assertEqual(paths["LH"].read_text().splitlines(), ["0003"])
            self.assertEqual(paths["HL"].read_text().splitlines(), ["0001"])
            self.assertEqual(paths["HH"].read_text().splitlines(), ["0000"])


if __name__ == "__main__":
    unittest.main()
