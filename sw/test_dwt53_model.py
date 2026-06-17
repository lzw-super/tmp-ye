import tempfile
import unittest
from pathlib import Path

from dwt53_model import (
    dwt53_forward_1d,
    dwt53_forward_2d,
    dwt53_forward_multilevel_2d,
    dwt53_inverse_1d,
    dwt53_inverse_2d,
    edge,
    flatten_row_major,
    floor_div_pow2,
    main as dwt53_main,
    multilevel_subband_shapes,
    subband_shapes,
    write_case_vectors,
    write_multilevel_case_vectors,
)


class TestDwt53Model(unittest.TestCase):
    def test_floor_div_pow2_uses_signed_floor_shift(self):
        self.assertEqual(floor_div_pow2(7, 1), 3)
        self.assertEqual(floor_div_pow2(-7, 1), -4)
        self.assertEqual(floor_div_pow2(-7, 2), -2)

    def test_edge_repeats_endpoints(self):
        seq = [10, 20, 30]
        self.assertEqual(edge(seq, -2), 10)
        self.assertEqual(edge(seq, -1), 10)
        self.assertEqual(edge(seq, 0), 10)
        self.assertEqual(edge(seq, 2), 30)
        self.assertEqual(edge(seq, 3), 30)

    def test_forward_1d_matches_hand_checked_example(self):
        low, high = dwt53_forward_1d([4, 8, 6, 10])
        self.assertEqual(low, [6, 8])
        self.assertEqual(high, [3, 4])

    def test_inverse_1d_reconstructs_short_and_random_like_vectors(self):
        vectors = [
            [5],
            [4, 8],
            [4, 8, 6],
            [4, 8, 6, 10],
            [0, 255, 1, 254, 2],
            [-3, 7, -11, 15, -19, 23, -29],
        ]

        for vector in vectors:
            with self.subTest(vector=vector):
                low, high = dwt53_forward_1d(vector)
                self.assertEqual(dwt53_inverse_1d(low, high), vector)

    def test_forward_2d_matches_hand_checked_2x2_example(self):
        result = dwt53_forward_2d([[1, 2], [3, 4]])
        self.assertEqual(result["LL"], [[3]])
        self.assertEqual(result["LH"], [[2]])
        self.assertEqual(result["HL"], [[1]])
        self.assertEqual(result["HH"], [[0]])

    def test_forward_2d_uses_ceil_floor_subband_shapes(self):
        image = [
            [0, 1, 2, 3, 4],
            [5, 6, 7, 8, 9],
            [10, 11, 12, 13, 14],
        ]

        result = dwt53_forward_2d(image)
        shapes = {band: (len(values), len(values[0]) if values else 0) for band, values in result.items()}
        self.assertEqual(shapes, subband_shapes(width=5, height=3))

    def test_inverse_2d_reconstructs_forward_2d_images(self):
        images = [
            [[7]],
            [[1, 2], [3, 4]],
            [
                [0, 1, 2, 3, 4],
                [5, 6, 7, 8, 9],
                [10, 11, 12, 13, 14],
            ],
            [[(x + y) & 1 for x in range(9)] for y in range(7)],
            [[(x * 17 + y * 31 + 3) % 256 for x in range(17)] for y in range(15)],
        ]

        for image in images:
            with self.subTest(height=len(image), width=len(image[0])):
                subbands = dwt53_forward_2d(image)
                restored = dwt53_inverse_2d(subbands, width=len(image[0]), height=len(image))
                self.assertEqual(restored, image)

    def test_forward_multilevel_2d_packs_deepest_level_then_parent_details(self):
        image = [[(x + y * 4) for x in range(4)] for y in range(4)]

        level1 = dwt53_forward_2d(image)
        level2 = dwt53_forward_2d(level1["LL"])
        result = dwt53_forward_multilevel_2d(image, levels=2)

        self.assertEqual(result["order"], ["LL2", "LH2", "HL2", "HH2", "LH1", "HL1", "HH1"])
        self.assertEqual(result["bands"]["LL2"], level2["LL"])
        self.assertEqual(result["bands"]["LH2"], level2["LH"])
        self.assertEqual(result["bands"]["HL2"], level2["HL"])
        self.assertEqual(result["bands"]["HH2"], level2["HH"])
        self.assertEqual(result["bands"]["LH1"], level1["LH"])
        self.assertEqual(result["bands"]["HL1"], level1["HL"])
        self.assertEqual(result["bands"]["HH1"], level1["HH"])
        self.assertEqual(
            result["packed"],
            flatten_row_major(level2["LL"])
            + flatten_row_major(level2["LH"])
            + flatten_row_major(level2["HL"])
            + flatten_row_major(level2["HH"])
            + flatten_row_major(level1["LH"])
            + flatten_row_major(level1["HL"])
            + flatten_row_major(level1["HH"]),
        )

    def test_multilevel_subband_shapes_describe_level2_and_level1_details(self):
        self.assertEqual(
            multilevel_subband_shapes(width=8, height=8, levels=2),
            {
                "LL2": (2, 2),
                "LH2": (2, 2),
                "HL2": (2, 2),
                "HH2": (2, 2),
                "LH1": (4, 4),
                "HL1": (4, 4),
                "HH1": (4, 4),
            },
        )

    def test_write_case_vectors_emits_meta_and_row_major_hex_files(self):
        image = [[1, 2], [3, 4]]

        with tempfile.TemporaryDirectory() as tmpdir:
            paths = write_case_vectors(
                image=image,
                out_dir=Path(tmpdir),
                case_name="case_unit",
                in_w=8,
                work_w=12,
            )

            self.assertEqual(set(paths), {"meta", "input", "LL", "LH", "HL", "HH"})
            self.assertIn("WIDTH=2\n", paths["meta"].read_text())
            self.assertIn("HEIGHT=2\n", paths["meta"].read_text())
            self.assertEqual(paths["input"].read_text().splitlines(), ["01", "02", "03", "04"])
            self.assertEqual(paths["LL"].read_text().splitlines(), ["003"])
            self.assertEqual(paths["LH"].read_text().splitlines(), ["002"])
            self.assertEqual(paths["HL"].read_text().splitlines(), ["001"])
            self.assertEqual(paths["HH"].read_text().splitlines(), ["000"])

    def test_write_multilevel_case_vectors_emits_meta_and_packed_files(self):
        image = [[(x + y * 4) for x in range(4)] for y in range(4)]

        with tempfile.TemporaryDirectory() as tmpdir:
            paths = write_multilevel_case_vectors(
                image=image,
                out_dir=Path(tmpdir),
                case_name="case_ml_unit",
                levels=2,
                in_w=8,
                work_w=12,
            )

            self.assertEqual(
                set(paths),
                {"meta", "input", "LL2", "LH2", "HL2", "HH2", "LH1", "HL1", "HH1"},
            )
            meta_text = paths["meta"].read_text()
            self.assertIn("LEVELS=2\n", meta_text)
            self.assertIn("SUBBAND_ORDER=LL2,LH2,HL2,HH2,LH1,HL1,HH1\n", meta_text)
            self.assertIn("LL2_WIDTH=1\n", meta_text)
            self.assertEqual(len(paths["input"].read_text().splitlines()), 16)
            self.assertEqual(len(paths["LL2"].read_text().splitlines()), 1)
            self.assertEqual(len(paths["LH1"].read_text().splitlines()), 4)

    def test_self_test_handles_single_pixel_empty_subbands(self):
        dwt53_main(["--self-test"])


if __name__ == "__main__":
    unittest.main()
