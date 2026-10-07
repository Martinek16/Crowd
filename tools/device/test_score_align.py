"""Music alignment (issue-28) recovers a known shift.  python tools/device/test_score_align.py"""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import score_device as sd  # noqa: E402

SR = 48000
rng = np.random.default_rng(7)


def music(dur_s):
    """Decaying noise bursts at random times: onsets with one true alignment."""
    y = 0.003 * rng.standard_normal(int(dur_s * SR))
    k = np.arange(int(0.08 * SR))
    for t in np.cumsum(rng.uniform(0.12, 0.6, int(dur_s * 3))):
        i = int(t * SR)
        if i + len(k) < len(y):
            y[i:i + len(k)] += rng.uniform(0.2, 0.8) * rng.standard_normal(len(k)) * np.exp(-k / (0.02 * SR))
    return y.astype(np.float32)


def phone(track, lag, music_delay=0.0):
    """Trace rows every 20 ms: rms of the 512-sample frame ENDING at the row time,
    the phone hearing the track (+ music_delay) then the marker, `lag` s after the file."""
    heard = sd.sync.played(np.concatenate([np.zeros(int(music_delay * SR), np.float32), track])[:len(track)], SR)
    tt = np.arange(0.013, lag + len(heard) / SR + 1.0, 0.02)
    end = np.round((tt - lag) * SR).astype(int)
    tv = np.array([np.sqrt(np.mean(heard[e - 512:e] ** 2)) if 512 <= e <= len(heard) else 0.0 for e in end])
    return tt, 0.3 * tv + 1e-4 * rng.random(len(tv))


LAG = 5.0
y = music(40)

# Marker 120 ms late (the click-tail case): the music finds the true lag.
lag, src, corr, _ = sd.align(*phone(y, LAG), y, SR, LAG + 0.12)
assert src == "music" and abs(lag - LAG) <= 0.003, (lag, src, corr)

# The music does not reach the phone (it hears other noise): the clicks carry it.
flat = (0.1 * rng.standard_normal(len(y))).astype(np.float32)
lag, src, _, _ = sd.align(*phone(flat, LAG), y, SR, LAG - 0.1)
assert src == "clicks" and abs(lag - LAG) <= 0.003, (lag, src)

# Music locked 200 ms off the clicks (a half-beat alias): the clicks win.
lag, src, _, _ = sd.align(*phone(y, LAG, music_delay=0.2), y, SR, LAG)
assert src == "clicks" and abs(lag - LAG) <= 0.003, (lag, src)

# Nothing heard: the marker's lag stands.
tt, tv = phone(y, LAG)
lag, src, _, _ = sd.align(tt, 1e-4 * rng.random(len(tv)), y, SR, LAG + 0.07)
assert src == "marker" and lag == LAG + 0.07, (lag, src)

print("ok")
