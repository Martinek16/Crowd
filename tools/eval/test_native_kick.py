"""Native kick onset (issue-31) through the REAL plugin on the JVM harness.

    python tools/eval/test_native_kick.py      # builds tools/jvm-harness (installDist) first

Written to break it:
  * a kick whose beat is 47 hops (ODD: kicks land alternately on reported and
    unreported hops) must show on EVERY beat, near the beat (peak-hold + age);
  * a sustained bass sine (no transient) must give no kick train;
  * a +12 dB gain step on that sine is one spike, not a drum;
  * silence gives kick 0 and the keys exist on every feature row.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
SR = 48000
HOP = 512
WIN = os.name == "nt"


def harness():
    env = dict(os.environ)
    jbr = Path(r"C:\Program Files\Android\Android Studio\jbr")
    if ("JAVA_HOME" not in env or "jdk-11" in env.get("JAVA_HOME", "")) and jbr.exists():
        env["JAVA_HOME"] = str(jbr)
    gradlew = ROOT / "android" / ("gradlew.bat" if WIN else "gradlew")
    subprocess.run([str(gradlew), "-p", str(ROOT / "tools/jvm-harness"), "installDist", "-q"], cwd=ROOT, env=env,
                   shell=WIN, check=True)
    exe = ROOT / "tools/jvm-harness/build/install/jvm-harness/bin" / ("jvm-harness.bat" if WIN else "jvm-harness")
    return exe, env


def run(exe, env, y, tmp, name):
    wav, out = tmp / f"{name}.wav", tmp / f"{name}.jsonl"
    sf.write(str(wav), np.clip(y, -1, 1).astype(np.float32), SR, subtype="PCM_16")
    subprocess.run([str(exe), "--wav", str(wav), "--out", str(out)], env=env, shell=WIN, check=True,
                   capture_output=True)
    return [json.loads(line) for line in out.read_text().splitlines() if '"features"' in line]


def kick_drum(n, at, amp=0.8):
    """Pitch-dropping sine kick (150 -> 50 Hz), 120 ms decay."""
    y = np.zeros(n)
    t = np.arange(int(0.25 * SR)) / SR
    k = amp * np.sin(2 * np.pi * (50 * t + 100 * 0.03 * (1 - np.exp(-t / 0.03)))) * np.exp(-t / 0.12)
    for a in at:
        i = int(a)
        m = min(len(k), n - i)
        if m > 0:
            y[i:i + m] += k[:m]
    return y


def main():
    exe, env = harness()
    tmp = Path(tempfile.mkdtemp(prefix="kick_"))
    n = SR * 20
    rng = np.random.default_rng(1)
    noise = 0.01 * rng.standard_normal(n)  # keeps the silence gate open between kicks

    # 1) 47-hop beat (~61.3 BPM), offset 3.3 hops so the kick sits mid-hop.
    beat = 47 * HOP
    at = np.arange(int(3.3 * HOP) + SR, n - SR // 2, beat)
    fr = run(exe, env, kick_drum(n, at) + noise, tmp, "click47")
    assert all("kick" in f and "kickAgeMs" in f for f in fr), "kick keys missing on a feature row"
    t = np.array([f["t"] for f in fr], float)
    k = np.array([f["kick"] for f in fr])
    age = np.array([f["kickAgeMs"] for f in fr], float)
    onset_ms = t - age
    hits, err = 0, []
    for a in at[2:]:
        a_ms = a / SR * 1000
        w = (t >= a_ms) & (t <= a_ms + 60)
        if w.any() and k[w].max() >= 0.5:
            hits += 1
            j = np.flatnonzero(w)[np.argmax(k[w])]
            err.append(onset_ms[j] - a_ms)
    assert hits == len(at) - 2, f"kick on {hits}/{len(at) - 2} beats (47-hop beat)"
    err = np.array(err)
    # the peak hop ENDS within one window after the attack; peak-hold age puts it back on its own hop
    assert (err >= 0).all() and (err <= 2 * HOP / SR * 1000 + 1).all(), f"kick time vs attack {err.min()}..{err.max()} ms"
    assert err.std() < 4.0, f"kick timing jitter sd {err.std():.1f} ms (age should remove the feature-row jitter)"
    off = np.ones(len(t), bool)
    for a in at:
        off &= np.abs(t - (a / SR * 1000 + 15)) > 150
    assert k[off & (t > 2000)].max() < 0.2, f"kick between beats {k[off & (t > 2000)].max():.2f}"

    # 2) sustained 110 Hz bass, slow 4 s swell, then a +12 dB step at 12 s.
    tt = np.arange(n) / SR
    env_ = 0.1 * (1 + 0.3 * np.sin(2 * np.pi * tt / 4))
    env_[tt >= 12] *= 4
    fr = run(exe, env, env_ * np.sin(2 * np.pi * 110 * tt) + noise, tmp, "bass")
    t = np.array([f["t"] for f in fr], float)
    k = np.array([f["kick"] for f in fr])
    steady = (t > 3000) & ((t < 11900) | (t > 12300))
    assert (k[steady] >= 0.5).sum() == 0, f"sustained bass gave {(k[steady] >= 0.5).sum()} kick frames"
    step = (t >= 11900) & (t <= 12300)
    assert (k[step] >= 0.5).sum() <= 2, f"gain step gave {(k[step] >= 0.5).sum()} kick frames (one spike allowed)"
    after = (t > 12300) & (t < 18000)
    assert (k[after] >= 0.3).sum() == 0, "a kick train after the gain step"

    # 3) silence -> 0
    fr = run(exe, env, np.zeros(SR * 3), tmp, "silence")
    assert max(f["kick"] for f in fr) == 0.0, "kick in silence"
    print("native kick: OK", tmp)


if __name__ == "__main__":
    main()
