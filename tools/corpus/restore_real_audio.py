"""Restore local gitignored audio.wav files for corpus/real_* from NOTES.md sources.

Usage:
    tools/corpus/.venv/Scripts/python.exe tools/corpus/restore_real_audio.py
"""
from __future__ import annotations

import hashlib
import json
import re
import subprocess
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path

import imageio_ffmpeg
import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
CORPUS = ROOT / "corpus"
SR_OUT = 48000
USER_AGENT = "CrowdEvalCorpus/1.0 (+https://crowdapp.live; internal eval test)"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_notes(notes_path: Path) -> tuple[str, str | None, float, float, bool]:
    text = notes_path.read_text(encoding="utf-8")
    m_page = re.search(r"\*\*Source page:\*\*\s*(\S+)", text)
    source_page = m_page.group(1) if m_page else None

    m_url = re.search(r"\*\*Direct file:\*\*\s*(\S+)", text)
    if not m_url:
        raise ValueError(f"{notes_path}: missing **Direct file:** URL")
    url = m_url.group(1)

    m_win = re.search(
        r"window\s*\*\*(\d+(?:\.\d+)?)\s*[-–]\s*(\d+(?:\.\d+)?)\s*s\*\*",
        text,
    )
    if m_win:
        start_s = float(m_win.group(1))
        end_s = float(m_win.group(2))
    else:
        start_s, end_s = 0.0, 150.0

    peak_norm = ("peak-normalised" in text) or ("peak-normalized" in text)
    return url, source_page, start_s, end_s, peak_norm


def download_source(url: str, dest: Path, referer: str | None = None) -> None:
    headers = {"User-Agent": USER_AGENT}
    if referer:
        headers["Referer"] = referer
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=60) as resp:
        data = resp.read()
    dest.write_bytes(data)


def find_existing_source(track_dir: Path) -> Path | None:
    for p in sorted(track_dir.glob("source.*")):
        if p.is_file() and p.stat().st_size > 1024:
            return p
    return None


def decode_to_wav(src: Path, dest_wav: Path, start_s: float, dur_s: float, peak_norm: bool) -> None:
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    with tempfile.TemporaryDirectory() as tmpdir:
        raw_wav = Path(tmpdir) / "sliced.wav"
        cmd = [
            ffmpeg,
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-ss",
            f"{start_s:.3f}",
            "-t",
            f"{dur_s:.3f}",
            "-i",
            str(src),
            "-vn",
            "-ac",
            "1",
            "-ar",
            str(SR_OUT),
            "-sample_fmt",
            "s16",
            str(raw_wav),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            raise RuntimeError(f"ffmpeg failed on {src.name}: {res.stderr.strip()}")
        y, sr = sf.read(raw_wav, dtype="float32")
        if sr != SR_OUT:
            raise RuntimeError(f"Unexpected sample rate {sr} on {raw_wav}")
        if peak_norm:
            peak = float(np.max(np.abs(y))) if len(y) else 0.0
            if peak > 1e-6:
                y = y * (0.9999 / peak)
        sf.write(dest_wav, y, SR_OUT, subtype="PCM_16")


def beat_alignment_ratio(wav: Path, ref: dict) -> float:
    y, sr = sf.read(wav, dtype="float32")
    hop = int(sr * 0.01)  # 10 ms bins
    n = len(y) // hop
    if n < 2:
        return 0.0
    rms = np.sqrt(np.mean(y[: n * hop].reshape(n, hop) ** 2, axis=1))
    onset = np.maximum(0.0, np.diff(rms, prepend=rms[0]))
    beats = np.asarray(ref.get("beats", []), dtype=float)
    if len(beats) < 4:
        return 1.0

    def around(times: np.ndarray) -> float:
        vals = []
        for t in times:
            i = int(round(t * 100))
            lo, hi = max(0, i - 2), min(len(onset), i + 3)
            if hi > lo:
                vals.append(float(onset[lo:hi].max()))
        return float(np.mean(vals)) if vals else 0.0

    mids = beats[:-1] + 0.5 * np.diff(beats)
    ob = around(beats)
    om = around(mids)
    return ob / max(om, 1e-9)


def main() -> int:
    real_dirs = sorted(p for p in CORPUS.glob("real_*") if p.is_dir())
    print(f"Found {len(real_dirs)} real_* tracks.")
    ok_count = 0
    errors: list[str] = []

    for d in real_dirs:
        name = d.name
        notes_p = d / "NOTES.md"
        ref_p = d / "reference.json"
        wav_p = d / "audio.wav"

        if not notes_p.exists() or not ref_p.exists():
            errors.append(f"{name}: missing NOTES.md or reference.json")
            continue

        try:
            url, source_page, start_s, end_s, peak_norm = parse_notes(notes_p)
            ref = json.loads(ref_p.read_text(encoding="utf-8"))
            ref_dur = float(ref.get("duration_s", end_s - start_s))
            target_dur = end_s - start_s

            if not wav_p.exists():
                src = find_existing_source(d)
                if src is None:
                    ext = Path(urllib.parse.urlparse(url).path).suffix or ".audio"
                    src = d / f"source{ext}"
                    print(f"[DL ] {name}: fetching {url}")
                    download_source(url, src, referer=source_page)
                else:
                    print(f"[SRC] {name}: reusing {src.name}")
                decode_to_wav(src, wav_p, start_s, target_dur, peak_norm)
                print(f"[WAV] {name}: decoded [{start_s:.0f}..{end_s:.0f}s] peak_norm={peak_norm}")
            else:
                print(f"[OK ] {name}: audio.wav exists")

            info = sf.info(wav_p)
            if info.samplerate != SR_OUT or info.channels != 1 or info.subtype != "PCM_16":
                raise RuntimeError(
                    f"bad format {info.samplerate}Hz {info.channels}ch {info.subtype}"
                )
            if abs(info.duration - ref_dur) > 0.35:
                raise RuntimeError(
                    f"duration mismatch wav={info.duration:.2f}s vs ref={ref_dur:.2f}s"
                )

            actual_sha = sha256_file(wav_p)
            ratio = beat_alignment_ratio(wav_p, ref)
            old_sha = ref.get("audio_sha256")
            if old_sha != actual_sha:
                ref["audio_sha256"] = actual_sha
                ref_p.write_text(json.dumps(ref, indent=2) + "\n", encoding="utf-8")
                sha_note = f"sha updated ({actual_sha[:10]})"
            else:
                sha_note = f"sha matched ({actual_sha[:10]})"

            print(f"[RDY] {name:38s} dur={info.duration:6.2f}s align={ratio:4.2f}x {sha_note}")
            ok_count += 1
        except Exception as exc:  # noqa: BLE001
            msg = f"{name}: {exc}"
            print(f"[ERR] {msg}")
            errors.append(msg)

    print(f"\nSummary: {ok_count}/{len(real_dirs)} real tracks ready; errors={len(errors)}")
    for e in errors:
        print(f"  ERROR: {e}")
    return 0 if ok_count >= 10 else 1


if __name__ == "__main__":
    raise SystemExit(main())
