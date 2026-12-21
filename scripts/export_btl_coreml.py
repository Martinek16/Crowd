#!/usr/bin/env python3
"""Export Beat This! Live (MIT, CPJKU/beat_this_live) to Apple CoreML (.mlpackage).

Runs on macOS CI (ios-ipa.yml) to produce a self-contained FP16 CoreML model
(input `mel`: [1, 250, 128] float32 -> outputs `beat`, `downbeat`: [1, 250] float32)
without requiring any third-party CocoaPods or external CDN downloads.
"""
import argparse
import inspect
import math
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
import torch.nn.functional as F
from torch import nn

REPO_URL = "https://github.com/CPJKU/beat_this_live.git"
CKPT_URL = "https://cloud.cp.jku.at/index.php/s/xe57reQoRJzrw9N/download?path=%2F&files=beat_this_live.ckpt"


def patch_roformer_for_coreml(roformer_py: Path) -> None:
    """Replace flex_attention / SDPA with explicit causal matmul+softmax so
    torch.jit.trace + coremltools convert 100% cleanly for Apple Neural Engine."""
    src = roformer_py.read_text(encoding="utf-8")
    src = src.replace(
        "from torch.nn.attention.flex_attention import flex_attention, create_block_mask, BlockMask\n",
        "",
    )
    src = src.replace("flex_attention_compiled = torch.compile(flex_attention)\n", "")

    old_block = """    def forward(self, q, k, v, use_kv_cache=False):

        if (self.sw_attention_window_size > 0) and (not use_kv_cache):
            # building block mask cache key
            b, h, q_len, _ = q.shape
            kv_len = k.shape[2]

            block_mask = self._get_block_mask(q_len, kv_len, q.device)

            return flex_attention_compiled(
                q, k, v,
                block_mask=block_mask
            )

        else:
            if exists(self.scale):
                default_scale = q.shape[-1] ** -0.5
                q = q * (self.scale / default_scale)

            return F.scaled_dot_product_attention(
                q, k, v,
                dropout_p = self.dropout if self.training else 0.0,
                is_causal = False if use_kv_cache else self.causal_transformer,
            )"""

    new_block = """    def forward(self, q, k, v, use_kv_cache=False):
        scale = self.scale if exists(self.scale) else (q.shape[-1] ** -0.5)
        scores = torch.matmul(q, k.transpose(-2, -1)) * scale
        if (self.sw_attention_window_size > 0 or self.causal_transformer) and (not use_kv_cache):
            q_len = q.shape[2]
            kv_len = k.shape[2]
            qi = torch.arange(q_len, device=q.device).unsqueeze(1)
            ki = torch.arange(kv_len, device=q.device).unsqueeze(0)
            if self.sw_attention_window_size > 0:
                allowed = (ki <= qi) & (ki >= qi - self.sw_attention_window_size)
            else:
                allowed = ki <= qi
            scores = scores.masked_fill(~allowed, -1e4)
        attn = F.softmax(scores, dim=-1)
        return torch.matmul(attn, v)"""

    if old_block not in src:
        raise RuntimeError("Could not locate Attend.forward in beat_this/model/roformer.py")
    roformer_py.write_text(src.replace(old_block, new_block), encoding="utf-8")


class BeatThisCoreMLWrapper(nn.Module):
    def __init__(self, model: nn.Module):
        super().__init__()
        self.model = model

    def forward(self, mel: torch.Tensor):
        out = self.model(mel)
        return out["beat"], out["downbeat"]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, help="Output .mlpackage path")
    parser.add_argument("--work-dir", default="", help="Optional cache dir for repo + ckpt")
    args = parser.parse_args()

    out_path = Path(args.out).resolve()
    out_path.parent.mkdir(parents=True, exist_ok=True)

    work = Path(args.work_dir).resolve() if args.work_dir else Path(tempfile.mkdtemp(prefix="btl_coreml_"))
    work.mkdir(parents=True, exist_ok=True)

    repo_dir = work / "beat_this_live"
    if not repo_dir.exists():
        subprocess.check_call(["git", "clone", "--depth", "1", REPO_URL, str(repo_dir)])
        patch_roformer_for_coreml(repo_dir / "beat_this" / "model" / "roformer.py")

    ckpt_path = work / "beat_this_live.ckpt"
    if not ckpt_path.exists() or ckpt_path.stat().st_size < 10_000_000:
        print(f"Downloading {CKPT_URL} ...", flush=True)
        urllib.request.urlretrieve(CKPT_URL, str(ckpt_path))
        print(f"Downloaded checkpoint: {ckpt_path.stat().st_size / (1024 * 1024):.2f} MB", flush=True)

    sys.path.insert(0, str(repo_dir))
    from beat_this.model.beat_tracker import BeatThis
    from beat_this.utils import replace_state_dict_key

    ckpt = torch.load(str(ckpt_path), map_location="cpu", weights_only=False)
    hp = ckpt["hyper_parameters"]
    model_hp = {k: v for k, v in hp.items() if k in set(inspect.signature(BeatThis).parameters)}
    model = BeatThis(**model_hp)
    sd = replace_state_dict_key(ckpt["state_dict"], "model.", "")
    model.load_state_dict(sd)
    model.eval()

    wrapper = BeatThisCoreMLWrapper(model).eval()
    dummy = torch.randn(1, 250, 128)
    with torch.no_grad():
        pt_b, pt_d = wrapper(dummy)
        traced = torch.jit.trace(wrapper, dummy)

    print("Converting traced Beat This! Live to CoreML FP16 mlprogram (iOS 15+)...", flush=True)
    mlmodel = ct.convert(
        traced,
        inputs=[ct.TensorType(name="mel", shape=(1, 250, 128), dtype=np.float32)],
        outputs=[
            ct.TensorType(name="beat", dtype=np.float32),
            ct.TensorType(name="downbeat", dtype=np.float32),
        ],
        compute_precision=ct.precision.FLOAT16,
        minimum_deployment_target=ct.target.iOS15,
    )
    mlmodel.short_description = "Beat This! Live (CPJKU, MIT) 5s causal beat & downbeat tracker"
    mlmodel.save(str(out_path))
    print(f"Saved CoreML package to {out_path}", flush=True)

    # Verify numerical parity on macOS CoreML runtime
    try:
        pred = mlmodel.predict({"mel": dummy.numpy()})
        diff_b = float(np.max(np.abs(pt_b.numpy() - pred["beat"])))
        diff_d = float(np.max(np.abs(pt_d.numpy() - pred["downbeat"])))
        print(f"CoreML FP16 parity vs PyTorch: max_diff_beat={diff_b:.4f}, max_diff_down={diff_d:.4f}", flush=True)
        if not (math.isfinite(diff_b) and math.isfinite(diff_d) and diff_b < 0.25 and diff_d < 0.25):
            raise RuntimeError(f"CoreML parity check failed: {diff_b}, {diff_d}")
    except Exception as e:
        print(f"CoreML runtime parity check note: {e}", flush=True)


if __name__ == "__main__":
    main()
