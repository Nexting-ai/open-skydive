"""Full-prefix reference against a live, revisable KV branch; no benchmark labels."""

import json
from pathlib import Path

import numpy as np
import torch
from PIL import Image, ImageDraw
from transformers import (
    AutoProcessor,
    Qwen2_5OmniThinkerConfig,
    Qwen2_5OmniThinkerForConditionalGeneration,
)

from .kernel import END, IMAGE, SYSTEM, Kernel


def tiny(path: Path):
    """Create a random CPU model for plumbing checks from a local config."""
    z = json.loads((path / "config.json").read_text())["thinker_config"]
    z["text_config"].update(
        hidden_size=128,
        intermediate_size=256,
        num_attention_heads=1,
        num_key_value_heads=1,
        num_hidden_layers=2,
        max_window_layers=2,
    )
    z["vision_config"].update(
        embed_dim=64,
        hidden_size=64,
        num_heads=4,
        depth=2,
        intermediate_size=128,
        out_hidden_size=128,
        fullatt_block_indexes=[1],
    )
    z["audio_config"].update(
        d_model=64,
        encoder_attention_heads=4,
        encoder_ffn_dim=128,
        encoder_layers=2,
        num_hidden_layers=2,
        output_dim=128,
    )
    m = Qwen2_5OmniThinkerForConditionalGeneration(Qwen2_5OmniThinkerConfig(**z)).eval()
    return m, AutoProcessor.from_pretrained(path, local_files_only=True, trust_remote_code=False)


@torch.inference_mode()
def probe(m, p) -> list[dict]:
    """Compare cached prefixes with a fresh full forward pass on generated signals."""
    rng = np.random.default_rng(1234)
    pcm = rng.standard_normal(32000).astype("float32") * 0.08
    im = Image.new("RGB", (224, 168), "white")
    ImageDraw.Draw(im).rectangle((8, 30, 85, 90), fill="blue")
    b = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    k = Kernel(m, p)

    def ref(pics, x):
        text = (
            SYSTEM
            + ("上一张画面（仅供回忆）：" + IMAGE + "\n" if len(pics) > 1 else "")
            + "当前画面："
            + IMAGE
            + "\n指令：<|audio_bos|><|AUDIO|><|audio_eos|>"
            + END
        )
        inp = p(
            text=text,
            images=pics,
            audio=[x],
            audio_kwargs={"max_length": ((len(x) + 479) // 160) * 160},
            return_tensors="pt",
        )
        return m(**inp.to(m.device), use_cache=False, return_dict=True).logits[:, -1].float()

    out = []
    k.frame(im)
    for i, n in enumerate([4800, 11520, 15360, 26560]):
        if i == 2:
            k.frame(b)
        x = pcm[:n]
        ncache = k.tokens
        test = k.decide(1, x, diagnose=True)
        control = ref([im, b] if i >= 2 else [im], x)
        cos = torch.nn.functional.cosine_similarity(test["logits"], control).item()
        delta = (test["logits"] - control).abs().max().item()
        same = bool(test["logits"].argmax() == control.argmax())
        if not (cos > 0.99 and k.cache.get_seq_length() == ncache):
            raise RuntimeError((i, cos, delta))
        if m.dtype == torch.float32:
            torch.testing.assert_close(test["logits"], control, atol=2e-4, rtol=1e-3)
        out.append({"samples": n, "cos": cos, "max_abs": delta, "same_top1": same, "cache": ncache})
    if not all(r["same_top1"] for r in out):
        raise RuntimeError(("top1 mismatch", out))
    k.receipt("1")
    k.frame(im)
    if k.receipts != ["1"] or k.guess is not None:
        raise RuntimeError("Receipt was lost or a stale hint persisted across a frame")
    r = k.decide(2, pcm[:3200])
    if r["audio_tokens"] != 5:
        raise RuntimeError("A new segment inherited samples from the previous segment")
    return out
