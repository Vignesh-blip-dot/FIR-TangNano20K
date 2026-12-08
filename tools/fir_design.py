"""Reproduce the Hamming-window coefficients using the standard library."""
from math import cos, pi, sin

from model import COEFFICIENTS


def design():
    taps = 16
    cutoff = 0.1  # Fraction of Nyquist
    impulse = []
    for k in range(taps):
        t = k - (taps - 1) / 2
        ideal = sin(pi * cutoff * t) / (pi * t)
        window = 0.54 - 0.46 * cos(2 * pi * k / (taps-1))
        impulse.append(ideal * window)
    return tuple(round(h * 128 / sum(impulse)) for h in impulse)


if __name__ == "__main__":
    coefficients = design()
    print("Q1.7 taps:", *coefficients)
    print("DC gain:", sum(coefficients)/128)
    if coefficients != COEFFICIENTS:
        raise SystemExit("Coefficient mismatch")
