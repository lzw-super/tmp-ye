"""Fixed-point golden reference model for CDF 9/7 DWT.

The RTL-facing 9/7 model uses Q2.14 lifting constants and rounds after
each constant multiplication. It intentionally emits integer subbands so
RTL can compare against deterministic golden vectors.
"""

from __future__ import annotations

import argparse
import random
from pathlib import Path

from dwt53_model import edge, flatten_row_major, subband_shapes


COEF_FRAC = 14
DWT97_COEFS_Q14 = {
    "ALPHA": -25987,
    "BETA": -868,
    "GAMMA": 14466,
    "DELTA": 7266,
    "K": 18835,
    "K_INV": 14252,
}


def signed_round_shift(value, shift=COEF_FRAC):
    if shift < 1:
        raise ValueError("shift must be positive")
    bias = 1 << (shift - 1)
    if value >= 0:
        return (value + bias) >> shift
    return (value + bias - 1) >> shift


def mul_q14(value, coef):
    return signed_round_shift(value * coef, COEF_FRAC)


def dwt97_forward_1d_fixed(x):
    low = list(x[0::2])
    high = list(x[1::2])

    if high:
        alpha = DWT97_COEFS_Q14["ALPHA"]
        beta = DWT97_COEFS_Q14["BETA"]
        gamma = DWT97_COEFS_Q14["GAMMA"]
        delta = DWT97_COEFS_Q14["DELTA"]

        for k, value in enumerate(high):
            high[k] = value + mul_q14(low[k] + edge(low, k + 1), alpha)

        for k, value in enumerate(low):
            low[k] = value + mul_q14(edge(high, k - 1) + edge(high, k), beta)

        for k, value in enumerate(high):
            high[k] = value + mul_q14(low[k] + edge(low, k + 1), gamma)

        for k, value in enumerate(low):
            low[k] = value + mul_q14(edge(high, k - 1) + edge(high, k), delta)

    k_low = DWT97_COEFS_Q14["K"]
    k_high = DWT97_COEFS_Q14["K_INV"]
    for k, value in enumerate(low):
        low[k] = mul_q14(value, k_low)
    for k, value in enumerate(high):
        high[k] = mul_q14(value, k_high)

    return low, high


def dwt97_forward_2d_fixed(image):
    if not image:
        raise ValueError("image must contain at least one row")
    width = len(image[0])
    if width == 0:
        raise ValueError("image rows must not be empty")
    if any(len(row) != width for row in image):
        raise ValueError("image must be rectangular")

    row_low = []
    row_high = []
    for row in image:
        low, high = dwt97_forward_1d_fixed(row)
        row_low.append(low)
        row_high.append(high)

    low_width = (width + 1) // 2
    high_width = width // 2
    ll = [[] for _ in range((len(image) + 1) // 2)]
    lh = [[] for _ in range(len(image) // 2)]
    hl = [[] for _ in range((len(image) + 1) // 2)]
    hh = [[] for _ in range(len(image) // 2)]

    for x in range(low_width):
        col = [row[x] for row in row_low]
        low_col, high_col = dwt97_forward_1d_fixed(col)
        for y, value in enumerate(low_col):
            ll[y].append(value)
        for y, value in enumerate(high_col):
            lh[y].append(value)

    for x in range(high_width):
        col = [row[x] for row in row_high]
        low_col, high_col = dwt97_forward_1d_fixed(col)
        for y, value in enumerate(low_col):
            hl[y].append(value)
        for y, value in enumerate(high_col):
            hh[y].append(value)

    return {"LL": ll, "LH": lh, "HL": hl, "HH": hh}


def write_case_vectors97(image, out_dir, case_name, in_w=8, work_w=16):
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    height = len(image)
    width = len(image[0]) if height else 0
    subbands = dwt97_forward_2d_fixed(image)

    input_digits = _hex_digits(in_w)
    work_digits = _hex_digits(work_w)
    paths = {
        "meta": out_dir / f"{case_name}_meta.txt",
        "input": out_dir / f"{case_name}_input.hex",
    }

    meta = [
        f"WIDTH={width}",
        f"HEIGHT={height}",
        f"IN_W={in_w}",
        f"WORK_W={work_w}",
        "WAVELET=CDF97_FIXED",
        f"COEF_FRAC={COEF_FRAC}",
        "ROUNDING=signed_round_to_nearest",
        "BOUNDARY=edge_repeat_on_split_sequences",
        "SUBBAND_ORDER=LL,LH,HL,HH",
    ]
    for band, (rows, cols) in subband_shapes(width, height).items():
        meta.append(f"{band}_HEIGHT={rows}")
        meta.append(f"{band}_WIDTH={cols}")
    paths["meta"].write_text("\n".join(meta) + "\n")

    _write_hex_lines(paths["input"], flatten_row_major(image), in_w, input_digits)
    for band in ("LL", "LH", "HL", "HH"):
        path = out_dir / f"{case_name}_{band.lower()}_exp.hex"
        paths[band] = path
        _write_hex_lines(path, flatten_row_major(subbands[band]), work_w, work_digits)

    return paths


def _hex_digits(width):
    if width < 1:
        raise ValueError("bit width must be positive")
    return (width + 3) // 4


def _to_twos_complement(value, width):
    mask = (1 << width) - 1
    return value & mask


def _write_hex_lines(path, values, width, digits):
    path.write_text("".join(f"{_to_twos_complement(value, width):0{digits}X}\n" for value in values))


def _self_test():
    rng = random.Random(97)
    for n in range(1, 65):
        for _ in range(20):
            vector = [rng.randint(-1024, 1023) for _ in range(n)]
            low, high = dwt97_forward_1d_fixed(vector)
            if len(low) != ((n + 1) // 2) or len(high) != (n // 2):
                raise AssertionError(f"1D shape mismatch n={n}")

    for height, width in ((1, 1), (2, 2), (3, 5), (8, 8), (9, 7), (17, 15)):
        image = [[rng.randint(0, 255) for _ in range(width)] for _ in range(height)]
        subbands = dwt97_forward_2d_fixed(image)
        expected_shapes = subband_shapes(width, height)
        for band, values in subbands.items():
            expected_rows, expected_cols = expected_shapes[band]
            if len(values) != expected_rows:
                raise AssertionError(f"{band} row mismatch {height}x{width}: {len(values)} != {expected_rows}")
            if expected_rows != 0 and any(len(row) != expected_cols for row in values):
                raise AssertionError(f"{band} column mismatch {height}x{width}")


def _demo_image(width, height, seed):
    rng = random.Random(seed)
    return [[rng.randint(0, 255) for _ in range(width)] for _ in range(height)]


def main(argv=None):
    parser = argparse.ArgumentParser(description="Fixed-point CDF 9/7 DWT golden model and vector writer")
    parser.add_argument("--self-test", action="store_true", help="run deterministic model self-tests")
    parser.add_argument("--write-case", metavar="NAME", help="write one random vector case")
    parser.add_argument("--out", type=Path, default=Path("vectors"), help="vector output directory")
    parser.add_argument("--width", type=int, default=8)
    parser.add_argument("--height", type=int, default=8)
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args(argv)

    if args.self_test:
        _self_test()
        print("PASS: dwt97_model self-test")

    if args.write_case:
        image = _demo_image(args.width, args.height, args.seed)
        paths = write_case_vectors97(image, args.out, args.write_case)
        for kind, path in paths.items():
            print(f"{kind}: {path}")

    if not args.self_test and not args.write_case:
        parser.print_help()


if __name__ == "__main__":
    main()
