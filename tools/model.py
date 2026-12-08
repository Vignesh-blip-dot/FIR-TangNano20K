"""Bit-accurate reference for the recovered Q1.7 filter."""
from collections import deque
from math import pi, sin

COEFFICIENTS = (0, 1, 2, 5, 9, 13, 16, 18, 18, 16, 13, 9, 5, 2, 1, 0)


class FIR:
    def __init__(self):
        self.history = deque([0] * 16, maxlen=16)

    def step(self, sample):
        self.history.appendleft(sample)
        return sum(x * h for x, h in zip(self.history, COEFFICIENTS))


def sawtooth(index):
    return ((index + 128) % 256) - 128


def mixed_tone(index):
    return round(60 * (sin(2*pi*.05*index) + sin(2*pi*.40*index)))
