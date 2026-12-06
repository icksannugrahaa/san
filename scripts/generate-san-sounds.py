#!/usr/bin/env python3
"""
Generate original synthesized droid/chime WAV sound pack for SAN (Sandroid Assistant Notch).
100% procedural PCM audio (44.1 kHz, 16-bit mono) — no external audio samples.
"""
import math
import os
import shutil
import struct
import wave

SAMPLE_RATE = 44100


def write_wav(path: str, samples: list[float]) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.82 / max(peak, 1e-6) if peak > 0.82 else 1.0
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        frames = bytearray()
        for s in samples:
            v = max(-1.0, min(1.0, s * scale))
            frames.extend(struct.pack("<h", int(v * 32767)))
        wf.writeframes(bytes(frames))


def env_ad(t: float, dur: float, attack: float = 0.008, power: float = 2.0) -> float:
    if t < 0.0 or t > dur:
        return 0.0
    if t < attack:
        return t / max(attack, 1e-6)
    rel = (dur - t) / max(dur - attack, 1e-6)
    return max(0.0, rel) ** power


def tone_segment(
    dur: float,
    f0: float,
    f1: float | None = None,
    amp: float = 0.45,
    attack: float = 0.008,
    decay_pow: float = 2.0,
    warmth: float = 0.22,
    vibrato_hz: float = 0.0,
    vibrato_depth: float = 0.0,
) -> list[float]:
    n = int(dur * SAMPLE_RATE)
    f_end = f0 if f1 is None else f1
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        u = t / max(dur, 1e-6)
        freq = f0 * ((f_end / f0) ** u) if f0 > 0 and f_end > 0 else f0
        if vibrato_hz > 0:
            freq *= 1.0 + vibrato_depth * math.sin(2.0 * math.pi * vibrato_hz * t)
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        # Warm droid timbre: fundamental sine + soft 2nd/3rd harmonics
        sig = (
            math.sin(phase)
            + warmth * 0.5 * math.sin(2.0 * phase)
            + warmth * 0.18 * math.sin(3.0 * phase)
        )
        out[i] = sig * amp * env_ad(t, dur, attack=attack, power=decay_pow)
    return out


def mix_notes(total_dur: float, events: list[tuple[float, list[float]]]) -> list[float]:
    n = int(total_dur * SAMPLE_RATE)
    buf = [0.0] * n
    for start_s, seg in events:
        idx0 = int(start_s * SAMPLE_RATE)
        for j, val in enumerate(seg):
            k = idx0 + j
            if 0 <= k < n:
                buf[k] += val
    return buf


def build_sounds() -> dict[str, list[float]]:
    return {
        "greet": mix_notes(0.46, [
            (0.00, tone_segment(0.16, 523.25, 659.25, amp=0.40)),
            (0.11, tone_segment(0.24, 659.25, 783.99, amp=0.42)),
            (0.22, tone_segment(0.22, 1046.50, 1046.50, amp=0.28, warmth=0.12)),
        ]),
        "greeting": mix_notes(0.54, [
            (0.00, tone_segment(0.14, 440.0, 554.37, amp=0.38)),
            (0.10, tone_segment(0.16, 659.25, 659.25, amp=0.40)),
            (0.21, tone_segment(0.30, 880.0, 987.77, amp=0.36, warmth=0.16)),
        ]),
        "open": mix_notes(0.22, [
            (0.00, tone_segment(0.14, 392.0, 622.25, amp=0.36, attack=0.005)),
            (0.06, tone_segment(0.15, 783.99, 880.0, amp=0.24)),
        ]),
        "close": mix_notes(0.20, [
            (0.00, tone_segment(0.14, 622.25, 349.23, amp=0.34, attack=0.005)),
            (0.05, tone_segment(0.13, 392.0, 293.66, amp=0.22)),
        ]),
        "peek": mix_notes(0.18, [
            (0.00, tone_segment(0.14, 493.88, 739.99, amp=0.30, attack=0.006)),
        ]),
        "hover": mix_notes(0.08, [
            (0.00, tone_segment(0.07, 740.0, 820.0, amp=0.16, attack=0.004, decay_pow=2.5)),
        ]),
        "tick": mix_notes(0.05, [
            (0.00, tone_segment(0.04, 1180.0, 920.0, amp=0.20, attack=0.002, decay_pow=3.2)),
        ]),
        "blip": mix_notes(0.10, [
            (0.00, tone_segment(0.09, 680.0, 860.0, amp=0.28, attack=0.004)),
        ]),
        "pop": mix_notes(0.12, [
            (0.00, tone_segment(0.09, 320.0, 760.0, amp=0.40, attack=0.003, decay_pow=2.6)),
        ]),
        "gulp": mix_notes(0.24, [
            (0.00, tone_segment(0.10, 480.0, 260.0, amp=0.35, attack=0.004)),
            (0.09, tone_segment(0.13, 280.0, 520.0, amp=0.36, attack=0.005)),
        ]),
        "attach": mix_notes(0.24, [
            (0.00, tone_segment(0.10, 523.25, 659.25, amp=0.34)),
            (0.08, tone_segment(0.15, 783.99, 783.99, amp=0.32)),
        ]),
        "send": mix_notes(0.22, [
            (0.00, tone_segment(0.18, 440.0, 1174.66, amp=0.34, attack=0.004, decay_pow=1.8)),
        ]),
        "approval": mix_notes(0.48, [
            (0.00, tone_segment(0.16, 587.33, 587.33, amp=0.40)),
            (0.14, tone_segment(0.16, 783.99, 783.99, amp=0.42)),
            (0.28, tone_segment(0.18, 880.0, 880.0, amp=0.34)),
        ]),
        "approve": mix_notes(0.30, [
            (0.00, tone_segment(0.12, 523.25, 659.25, amp=0.38)),
            (0.09, tone_segment(0.20, 783.99, 1046.50, amp=0.40)),
        ]),
        "question": mix_notes(0.42, [
            (0.00, tone_segment(0.15, 493.88, 587.33, amp=0.38)),
            (0.14, tone_segment(0.24, 587.33, 880.0, amp=0.38, vibrato_hz=6.0, vibrato_depth=0.015)),
        ]),
        "finish": mix_notes(0.56, [
            (0.00, tone_segment(0.16, 523.25, 523.25, amp=0.38)),
            (0.11, tone_segment(0.18, 659.25, 659.25, amp=0.38)),
            (0.22, tone_segment(0.32, 783.99, 1046.50, amp=0.42, warmth=0.14)),
        ]),
        "proud": mix_notes(0.52, [
            (0.00, tone_segment(0.14, 587.33, 587.33, amp=0.36)),
            (0.10, tone_segment(0.14, 739.99, 739.99, amp=0.38)),
            (0.20, tone_segment(0.30, 880.0, 1174.66, amp=0.40)),
        ]),
        "work": mix_notes(0.24, [
            (0.00, tone_segment(0.09, 520.0, 580.0, amp=0.26)),
            (0.10, tone_segment(0.12, 640.0, 680.0, amp=0.26)),
        ]),
        "think": mix_notes(0.36, [
            (0.00, tone_segment(0.14, 420.0, 460.0, amp=0.25, vibrato_hz=5.0, vibrato_depth=0.02)),
            (0.15, tone_segment(0.18, 480.0, 520.0, amp=0.24, vibrato_hz=5.0, vibrato_depth=0.02)),
        ]),
        "search": mix_notes(0.34, [
            (0.00, tone_segment(0.10, 620.0, 740.0, amp=0.26)),
            (0.09, tone_segment(0.10, 740.0, 880.0, amp=0.26)),
            (0.18, tone_segment(0.14, 880.0, 780.0, amp=0.24)),
        ]),
        "error": mix_notes(0.42, [
            (0.00, tone_segment(0.18, 349.23, 293.66, amp=0.42, warmth=0.35)),
            (0.16, tone_segment(0.24, 277.18, 220.0, amp=0.44, warmth=0.35)),
        ]),
        "rate": mix_notes(0.46, [
            (0.00, tone_segment(0.16, 440.0, 392.0, amp=0.36, warmth=0.28)),
            (0.18, tone_segment(0.24, 349.23, 311.13, amp=0.36, warmth=0.28)),
        ]),
        "annoyed": mix_notes(0.30, [
            (0.00, tone_segment(0.12, 330.0, 260.0, amp=0.38, warmth=0.4)),
            (0.12, tone_segment(0.16, 290.0, 210.0, amp=0.38, warmth=0.4)),
        ]),
        "slap": mix_notes(0.18, [
            (0.00, tone_segment(0.06, 220.0, 95.0, amp=0.46, attack=0.002, decay_pow=3.0, warmth=0.45)),
            (0.03, tone_segment(0.13, 520.0, 240.0, amp=0.30, attack=0.003, decay_pow=2.5)),
        ]),
        "dizzy": mix_notes(0.55, [
            (0.00, tone_segment(0.52, 620.0, 340.0, amp=0.36, vibrato_hz=12.0, vibrato_depth=0.14)),
        ]),
        "love": mix_notes(0.44, [
            (0.00, tone_segment(0.16, 659.25, 783.99, amp=0.34)),
            (0.12, tone_segment(0.18, 783.99, 987.77, amp=0.36)),
            (0.22, tone_segment(0.20, 1046.50, 1318.51, amp=0.30, warmth=0.10)),
        ]),
        "wink": mix_notes(0.22, [
            (0.00, tone_segment(0.08, 783.99, 987.77, amp=0.30)),
            (0.08, tone_segment(0.12, 1174.66, 1046.50, amp=0.28)),
        ]),
        "sleep": mix_notes(0.58, [
            (0.00, tone_segment(0.26, 440.0, 349.23, amp=0.24, attack=0.03, decay_pow=1.6)),
            (0.22, tone_segment(0.34, 329.63, 246.94, amp=0.22, attack=0.04, decay_pow=1.8)),
        ]),
        "yawn": mix_notes(0.56, [
            (0.00, tone_segment(0.22, 340.0, 480.0, amp=0.25, attack=0.04)),
            (0.18, tone_segment(0.36, 480.0, 230.0, amp=0.26, attack=0.03, decay_pow=1.5)),
        ]),
    }


ANDROID_SUBSET = [
    "annoyed", "approval", "dizzy", "error", "finish", "greet", "love",
    "question", "rate", "search", "slap", "sleep", "think", "work",
]


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    apple_dir = os.path.join(root, "SanApple", "Resources", "sounds")
        android_dir = os.path.join(root, "android", "app", "src", "main", "res", "raw")

    sounds = build_sounds()
    for name, samples in sounds.items():
        wav_path = os.path.join(apple_dir, f"{name}.wav")
        write_wav(wav_path, samples)
        if name in ANDROID_SUBSET:
            shutil.copy2(wav_path, os.path.join(android_dir, f"{name}.wav"))
    print(f"Generated {len(sounds)} SAN sounds in {apple_dir} and {len(ANDROID_SUBSET)} in {android_dir}")


if __name__ == "__main__":
    main()
