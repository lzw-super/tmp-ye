import random
import unittest

from csd_const_mult import DWT97_COEFS_Q14, const_mult_shift_add, csd_terms
from dwt97_model import DWT97_COEFS_Q14 as MODEL_DWT97_COEFS_Q14


class TestCsdConstMult(unittest.TestCase):
    def test_coefficients_match_dwt97_model(self):
        self.assertEqual(DWT97_COEFS_Q14, MODEL_DWT97_COEFS_Q14)

    def test_csd_terms_reconstruct_coefficients(self):
        for name, coef in DWT97_COEFS_Q14.items():
            with self.subTest(name=name):
                terms = csd_terms(coef)
                reconstructed = sum(sign * (1 << shift) for sign, shift in terms)
                shifts = [shift for _, shift in terms]

                self.assertEqual(reconstructed, coef)
                self.assertEqual(len(shifts), len(set(shifts)))
                self.assertTrue(all(sign in (-1, 1) for sign, _ in terms))
                self.assertTrue(
                    all(abs(a - b) > 1 for a, b in zip(shifts, shifts[1:])),
                    f"{name} has adjacent non-zero CSD terms: {terms}",
                )

    def test_shift_add_products_are_bit_exact(self):
        rng = random.Random(97)
        values = [
            -(1 << 21),
            -(1 << 21) + 1,
            -65536,
            -1024,
            -3,
            -1,
            0,
            1,
            3,
            1024,
            65535,
            (1 << 21) - 1,
        ]
        values.extend(rng.randint(-(1 << 21), (1 << 21) - 1) for _ in range(512))

        for name, coef in DWT97_COEFS_Q14.items():
            for value in values:
                with self.subTest(name=name, value=value):
                    self.assertEqual(const_mult_shift_add(value, coef), value * coef)


if __name__ == "__main__":
    unittest.main()
