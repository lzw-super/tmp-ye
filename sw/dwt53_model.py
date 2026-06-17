"""Golden reference model for CDF 5/3 DWT.

The model intentionally mirrors the RTL-facing specification:
split samples into even/odd sequences, repeat endpoints on split
sequences, and use signed floor division for right shifts.
"""

from __future__ import annotations

import argparse
import random
from pathlib import Path


def floor_div_pow2(value, shift):
    if shift < 0:
        raise ValueError("shift must be non-negative")
    return value // (1 << shift)


def edge(seq, index):
    if not seq:
        raise ValueError("edge() requires a non-empty sequence")
    if index < 0:
        return seq[0]
    if index >= len(seq):
        return seq[-1]
    return seq[index]


def dwt53_forward_1d(x):
    low = list(x[0::2])
    high = list(x[1::2])

    if not high:
        return low, high

    for k, value in enumerate(high):
        prediction = floor_div_pow2(low[k] + edge(low, k + 1), 1)
        high[k] = value - prediction

    for k, value in enumerate(low):
        update = floor_div_pow2(edge(high, k - 1) + edge(high, k) + 2, 2)
        low[k] = value + update

    return low, high


def dwt53_inverse_1d(low, high):
    low = list(low)
    high = list(high)

    if high:
        for k, value in enumerate(low):
            update = floor_div_pow2(edge(high, k - 1) + edge(high, k) + 2, 2)
            low[k] = value - update

        for k, value in enumerate(high):
            prediction = floor_div_pow2(low[k] + edge(low, k + 1), 1)
            high[k] = value + prediction

    restored = []
    for k, value in enumerate(low):
        restored.append(value)
        if k < len(high):
            restored.append(high[k])
    return restored


def dwt53_forward_2d(image):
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
        low, high = dwt53_forward_1d(row)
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
        low_col, high_col = dwt53_forward_1d(col)
        for y, value in enumerate(low_col):
            ll[y].append(value)
        for y, value in enumerate(high_col):
            lh[y].append(value)

    for x in range(high_width):
        col = [row[x] for row in row_high]
        low_col, high_col = dwt53_forward_1d(col)
        for y, value in enumerate(low_col):
            hl[y].append(value)
        for y, value in enumerate(high_col):
            hh[y].append(value)

    return {"LL": ll, "LH": lh, "HL": hl, "HH": hh}


def dwt53_forward_multilevel_2d(image, levels=2):
    if levels < 1:
        raise ValueError("levels must be positive")

    level_results = []
    current = image
    for _level in range(1, levels + 1):
        subbands = dwt53_forward_2d(current)
        level_results.append(subbands)
        current = subbands["LL"]

    order = []
    bands = {}

    deepest = levels
    deepest_bands = level_results[-1]
    for band in ("LL", "LH", "HL", "HH"):
        name = f"{band}{deepest}"
        order.append(name)
        bands[name] = deepest_bands[band]

    for level in range(levels - 1, 0, -1):
        for band in ("LH", "HL", "HH"):
            name = f"{band}{level}"
            order.append(name)
            bands[name] = level_results[level - 1][band]

    packed = []
    for name in order:
        packed.extend(flatten_row_major(bands[name]))

    return {
        "levels": level_results,
        "order": order,
        "bands": bands,
        "packed": packed,
    }


def dwt53_inverse_2d(subbands, width, height):
    if width < 1 or height < 1:
        raise ValueError("width and height must be positive")
    for band in ("LL", "LH", "HL", "HH"):
        if band not in subbands:
            raise ValueError(f"missing subband {band}")

    shapes = subband_shapes(width, height)
    for band, (rows, cols) in shapes.items():
        values = subbands[band]
        if len(values) != rows:
            raise ValueError(f"{band} row mismatch: {len(values)} != {rows}")
        if any(len(row) != cols for row in values):
            raise ValueError(f"{band} column mismatch")

    low_w = (width + 1) // 2
    high_w = width // 2
    low_h = (height + 1) // 2
    high_h = height // 2
    ll = subbands["LL"]
    lh = subbands["LH"]
    hl = subbands["HL"]
    hh = subbands["HH"]

    row_low = [[0 for _ in range(low_w)] for _ in range(height)]
    row_high = [[0 for _ in range(high_w)] for _ in range(height)]

    for x in range(low_w):
        low_col = [ll[y][x] for y in range(low_h)]
        high_col = [lh[y][x] for y in range(high_h)]
        col = dwt53_inverse_1d(low_col, high_col)
        for y, value in enumerate(col):
            row_low[y][x] = value

    for x in range(high_w):
        low_col = [hl[y][x] for y in range(low_h)]
        high_col = [hh[y][x] for y in range(high_h)]
        col = dwt53_inverse_1d(low_col, high_col)
        for y, value in enumerate(col):
            row_high[y][x] = value

    restored = []
    for y in range(height):
        restored.append(dwt53_inverse_1d(row_low[y], row_high[y]))
    return restored


def subband_shapes(width, height):
    if width < 1 or height < 1:
        raise ValueError("width and height must be positive")
    low_w = (width + 1) // 2
    high_w = width // 2
    low_h = (height + 1) // 2
    high_h = height // 2
    return {
        "LL": (low_h, low_w),
        "LH": (high_h, low_w),
        "HL": (low_h, high_w),
        "HH": (high_h, high_w),
    }


def multilevel_subband_shapes(width, height, levels=2):
    if levels < 1:
        raise ValueError("levels must be positive")

    level_shapes = []
    current_w = width
    current_h = height
    for _level in range(1, levels + 1):
        shapes = subband_shapes(current_w, current_h)
        level_shapes.append(shapes)
        current_h, current_w = shapes["LL"]

    ordered = {}
    for band, shape in level_shapes[-1].items():
        ordered[f"{band}{levels}"] = shape
    for level in range(levels - 1, 0, -1):
        for band in ("LH", "HL", "HH"):
            ordered[f"{band}{level}"] = level_shapes[level - 1][band]
    return ordered


def flatten_row_major(matrix):
    return [value for row in matrix for value in row]


def write_case_vectors(image, out_dir, case_name, in_w=8, work_w=12):
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    height = len(image)
    width = len(image[0]) if height else 0
    subbands = dwt53_forward_2d(image)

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


def write_multilevel_case_vectors(image, out_dir, case_name, levels=2, in_w=8, work_w=12):
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    height = len(image)
    width = len(image[0]) if height else 0
    result = dwt53_forward_multilevel_2d(image, levels=levels)
    shapes = multilevel_subband_shapes(width, height, levels=levels)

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
        f"LEVELS={levels}",
        "BOUNDARY=edge_repeat_on_split_sequences",
        f"SUBBAND_ORDER={','.join(result['order'])}",
    ]
    for name in result["order"]:
        rows, cols = shapes[name]
        meta.append(f"{name}_HEIGHT={rows}")
        meta.append(f"{name}_WIDTH={cols}")
    paths["meta"].write_text("\n".join(meta) + "\n")

    _write_hex_lines(paths["input"], flatten_row_major(image), in_w, input_digits)
    for name in result["order"]:
        path = out_dir / f"{case_name}_{name.lower()}_exp.hex"
        paths[name] = path
        _write_hex_lines(path, flatten_row_major(result["bands"][name]), work_w, work_digits)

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
    for n in range(1, 129):
        for _ in range(100):
            vector = [random.randint(-2048, 2047) for _ in range(n)]
            low, high = dwt53_forward_1d(vector)
            restored = dwt53_inverse_1d(low, high)
            if restored != vector:
                raise AssertionError(f"1D reconstruct mismatch n={n}: {vector} != {restored}")

    for height, width in ((1, 1), (2, 2), (3, 5), (8, 8), (9, 7), (17, 15), (64, 64)):
        image = [[random.randint(0, 255) for _ in range(width)] for _ in range(height)]
        subbands = dwt53_forward_2d(image)
        expected_shapes = subband_shapes(width, height)
        for band, values in subbands.items():
            expected_rows, expected_cols = expected_shapes[band]
            if len(values) != expected_rows:
                raise AssertionError(f"{band} row mismatch {height}x{width}: {len(values)} != {expected_rows}")
            if expected_rows == 0:
                if values:
                    raise AssertionError(f"{band} expected empty rows for {height}x{width}")
            elif any(len(row) != expected_cols for row in values):
                actual_cols = [len(row) for row in values]
                raise AssertionError(f"{band} column mismatch {height}x{width}: {actual_cols} != {expected_cols}")
        restored = dwt53_inverse_2d(subbands, width=width, height=height)
        if restored != image:
            raise AssertionError(f"2D reconstruct mismatch {height}x{width}")

        multilevel = dwt53_forward_multilevel_2d(image, levels=2)
        if len(multilevel["packed"]) != (width * height):
            raise AssertionError(f"2-level packed count mismatch {height}x{width}")


def _demo_image(width, height, seed):
    rng = random.Random(seed)
    return [[rng.randint(0, 255) for _ in range(width)] for _ in range(height)]


def main(argv=None):
    parser = argparse.ArgumentParser(description="CDF 5/3 DWT golden model and vector writer")
    parser.add_argument("--self-test", action="store_true", help="run deterministic model self-tests")
    parser.add_argument("--write-case", metavar="NAME", help="write one random vector case")
    parser.add_argument("--out", type=Path, default=Path("vectors"), help="vector output directory")
    parser.add_argument("--width", type=int, default=8)
    parser.add_argument("--height", type=int, default=8)
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args(argv)

    if args.self_test:
        _self_test()
        print("PASS: dwt53_model self-test")

    if args.write_case:
        image = _demo_image(args.width, args.height, args.seed)
        paths = write_case_vectors(image, args.out, args.write_case)
        for kind, path in paths.items():
            print(f"{kind}: {path}")

    if not args.self_test and not args.write_case:
        parser.print_help()


if __name__ == "__main__":
    main()
