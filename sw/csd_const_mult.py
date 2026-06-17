"""CSD/NAF helpers for DWT 9/7 fixed constant multipliers."""

from __future__ import annotations

from dwt97_model import DWT97_COEFS_Q14

CsdTerm = tuple[int, int]


def _naf_terms_positive(value: int) -> tuple[CsdTerm, ...]:
    if value < 0:
        raise ValueError("value must be non-negative")

    terms: list[CsdTerm] = []
    shift = 0
    work = value
    while work:
        if work & 1:
            digit = 2 - (work & 3) if (work & 3) == 3 and work != 1 else 1
            terms.append((digit, shift))
            work -= digit
        work >>= 1
        shift += 1
    return tuple(terms)


def csd_terms(coef: int) -> tuple[CsdTerm, ...]:
    """Return signed CSD/NAF terms as ``(sign, left_shift)`` pairs."""

    if coef == 0:
        return ()

    coef_sign = -1 if coef < 0 else 1
    return tuple((coef_sign * sign, shift) for sign, shift in _naf_terms_positive(abs(coef)))


def const_mult_shift_add(value: int, coef: int) -> int:
    """Multiply by a constant using only shifts, adds, and subtracts."""

    total = 0
    for sign, shift in csd_terms(coef):
        term = value << shift
        total = total + term if sign > 0 else total - term
    return total


def format_terms(coef: int) -> str:
    """Format terms as a compact expression for documentation/code review."""

    parts = []
    for index, (sign, shift) in enumerate(csd_terms(coef)):
        op = "-" if sign < 0 else "+"
        if index == 0:
            op = "-" if sign < 0 else ""
        parts.append(f"{op}(x << {shift})" if op else f"(x << {shift})")
    return " ".join(parts) if parts else "0"
