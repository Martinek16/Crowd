"""The sync marker device-test plays before every track.

Music repeats — a house loop has the same rms envelope every bar — so aligning a
phone log to a file by the music alone can lock one bar off (measured: 13.6 s
instead of 5.3 s on synth_fotf_b3_124_house). The marker is 2 s of silence, five
loud clicks at deliberately irregular gaps, then 2 s of silence: its envelope
matches itself at exactly one lag.
"""
import numpy as np

LEAD_S = 2.0
CLICKS_S = (0.0, 0.31, 0.83, 1.12, 1.74)
TAIL_S = 2.0
MARKER_S = LEAD_S + CLICKS_S[-1] + 0.1 + TAIL_S


def marker(sr: int) -> np.ndarray:
    out = np.zeros(int(MARKER_S * sr), dtype=np.float32)
    n = int(0.03 * sr)
    t = np.arange(n) / sr
    click = (0.8 * np.sin(2 * np.pi * 2000 * t) * np.exp(-t / 0.008)).astype(np.float32)
    for c in CLICKS_S:
        i = int((LEAD_S + c) * sr)
        out[i:i + n] += click
    return out


def played(track: np.ndarray, sr: int) -> np.ndarray:
    """What the laptop plays: marker, then the track (mono float)."""
    return np.concatenate([marker(sr), track.astype(np.float32)])
