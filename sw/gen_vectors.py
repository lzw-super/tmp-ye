"""Generate deterministic DWT53 golden vectors for RTL simulation."""

from __future__ import annotations

import argparse
import random
from pathlib import Path

from dwt53_model import write_case_vectors, write_multilevel_case_vectors
from dwt97_model import write_case_vectors97


def image_zero(width, height):
    return [[0 for _ in range(width)] for _ in range(height)]


def image_constant(width, height, value):
    return [[value for _ in range(width)] for _ in range(height)]


def image_ramp_x(width, height):
    return [[(x + y * width) & 0xFF for x in range(width)] for y in range(height)]


def image_impulse(width, height, x, y, value=255):
    image = image_zero(width, height)
    image[y][x] = value
    return image


def image_checker(width, height):
    return [[255 if (x + y) & 1 else 0 for x in range(width)] for y in range(height)]


def image_random(width, height, rng):
    return [[rng.randint(0, 255) for _ in range(width)] for _ in range(height)]


def generate_cases(out_dir, cases="basic,random,odd", seed=1):
    out_dir = Path(out_dir)
    selected = {item.strip() for item in cases.split(",") if item.strip()}
    rng = random.Random(seed)
    specs = []

    if "basic" in selected:
        specs.extend(
            [
                ("zero_8x8", image_zero(8, 8)),
                ("checker_9x7", image_checker(9, 7)),
            ]
        )

    if "random" in selected:
        specs.extend(
            [
                ("random_8x8", image_random(8, 8, rng)),
                ("random_16x16", image_random(16, 16, rng)),
                ("random_64x64", image_random(64, 64, rng)),
            ]
        )

    if "odd" in selected:
        specs.extend(
            [
                ("ramp_17x15", image_ramp_x(17, 15)),
                ("impulse_corner_9x7", image_impulse(9, 7, 0, 0)),
                ("constant_17x15", image_constant(17, 15, 127)),
            ]
        )

    if "multilevel" in selected:
        specs.extend(
            [
                ("multilevel_zero_8x8", image_zero(8, 8), 2),
                ("multilevel_checker_9x7", image_checker(9, 7), 2),
                ("multilevel_random_16x14", image_random(16, 14, rng), 2),
                ("multilevel_ramp_17x15", image_ramp_x(17, 15), 2),
            ]
        )

    if "cdf97" in selected:
        specs.extend(
            [
                ("dwt97_zero_8x8", image_zero(8, 8), "cdf97"),
                ("dwt97_checker_9x7", image_checker(9, 7), "cdf97"),
                ("dwt97_random_8x8", image_random(8, 8, rng), "cdf97"),
                ("dwt97_ramp_17x15", image_ramp_x(17, 15), "cdf97"),
            ]
        )

    unknown = selected - {"basic", "random", "odd", "multilevel", "cdf97"}
    if unknown:
        raise ValueError(f"unknown case group(s): {', '.join(sorted(unknown))}")

    case_names = []
    for index, spec in enumerate(specs):
        if len(spec) == 2:
            name, image = spec
            levels = 1
        else:
            name, image, levels = spec
        case_name = f"case_{index:03d}_{name}"
        if levels == "cdf97":
            write_case_vectors97(image=image, out_dir=out_dir, case_name=case_name)
        elif levels == 1:
            write_case_vectors(image=image, out_dir=out_dir, case_name=case_name)
        else:
            write_multilevel_case_vectors(image=image, out_dir=out_dir, case_name=case_name, levels=levels)
        case_names.append(case_name)

    return case_names


def main(argv=None):
    parser = argparse.ArgumentParser(description="Generate DWT53 RTL golden vectors")
    parser.add_argument("--out", type=Path, default=Path("vectors"))
    parser.add_argument("--cases", default="basic,random,odd")
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args(argv)

    case_names = generate_cases(args.out, cases=args.cases, seed=args.seed)
    for case_name in case_names:
        print(case_name)
    print(f"PASS: generated {len(case_names)} case(s) under {args.out}")


if __name__ == "__main__":
    main()
