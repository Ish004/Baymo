#!/usr/bin/env python3
"""Writes the CSV recordings bundled with the app (ECG/Samples).

Uses the same heartbeat model as ECG/Signal/SyntheticECGSignal.swift, so the normal sample
matches the demo child's baseline. Run from the repo root: python3 scripts/make_sample_recordings.py
"""
import math
import random
from pathlib import Path

WAVES = [(-0.16, 0.12, 0.022), (-0.03, -0.12, 0.009), (0.0, 1.0, 0.011), (0.03, -0.25, 0.01), (0.24, 0.28, 0.04)]
LEADS = [("I", 0.6), ("II", 1.0), ("V1", -0.5)]
RATE = 250
SECONDS = 30
LOOSE_NOISE = 0.6
OUT = Path(__file__).resolve().parent.parent / "ECG" / "Samples"


def beat_times(heart_rate, end, irregular):
    interval = 60 / heart_rate
    times, t, beat = [], 0.35, 0
    while t < end:
        times.append(t)
        jitter = 0.35 * math.sin(beat * 2.7 + 1.3) if irregular else 0.03 * math.sin(beat * 1.9)
        t += interval * (1 + jitter)
        beat += 1
    return times


def heart(heart_rate, irregular):
    beats = beat_times(heart_rate, SECONDS + 1, irregular)
    samples = []
    for index in range(SECONDS * RATE):
        t = index / RATE
        voltage = sum(
            height * math.exp(-((t - beat - offset) ** 2) / (2 * width * width))
            for beat in beats if abs(t - beat) < 0.5
            for (offset, height, width) in WAVES
        )
        samples.append(voltage + 0.05 * math.sin(2 * math.pi * 0.25 * t))
    return samples


def write(name, heart_rate, irregular=False, loose=None, seed=1):
    rng = random.Random(seed)

    def electrode(code):
        return rng.uniform(-LOOSE_NOISE, LOOSE_NOISE) if loose == code else 0.0

    lines = [f"# sampleRate={RATE}", "# units=mV", "# device=Sample vest recording", ",".join(n for n, _ in LEADS)]
    for v in heart(heart_rate, irregular):
        ra, la, ll, v1 = electrode("RA"), electrode("LA"), electrode("LL"), electrode("V1")
        extra = {"I": la - ra, "II": ll - ra, "V1": v1}
        values = [scale * v + extra[lead] + rng.uniform(-0.01, 0.01) for lead, scale in LEADS]
        lines.append(",".join(f"{x:.4f}" for x in values))
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.csv").write_text("\n".join(lines) + "\n")


write("sample-normal", 102)
write("sample-loose", 102, loose="LA")
write("sample-irregular", 150, irregular=True)
