"""Single-writer Qwen2.5-Omni inference. Frozen weights. Each clip owns its KV state."""

from dataclasses import dataclass

import numpy as np
import torch
from PIL import Image

from .audio_front import AudioFront

SYSTEM = (
    "<|im_start|>system\n你是屏幕操作助手。按用户最终的中文指令选择数字，"
    "改口以后只听最后的要求。默认操作当前画面，只有明确问刚才时才参考历史。"
    "只输出所选的一个阿拉伯数字。停止只输出X。不要解释。<|im_end|>\n<|im_start|>user\n"
)
IMAGE = "<|vision_bos|><|IMAGE|><|vision_eos|>"
END = "<|im_end|>\n<|im_start|>assistant\n"


@dataclass
class Picture:
    embeddings: torch.Tensor
    ids: torch.Tensor
    grid: torch.Tensor


class Kernel:
    """Own only the stable KV prefix and two visual observations.

    The active speech segment is an append-only PCM prefix. Its provisional
    decode is rolled back after each inference, including on cancelled work.
    Only a verified host action is written back by receipt().
    """

    def __init__(self, thinker, processor):
        self.m = thinker
        self.p = processor
        self.device = thinker.device
        self.front = AudioFront(self.device)
        self.cache = None
        self.tokens = self.pos = 0
        self.history: Picture | None = None
        self.current: Picture | None = None
        self.spoken = 0
        self.used = 0
        self.receipts: list[str] = []
        self.guess = None
        self._stable(self.embed(SYSTEM))
        self.system = self.tokens, self.pos

    def embed(self, text: str) -> torch.Tensor:
        return self.m.get_input_embeddings()(self.ids(text))

    def ids(self, text: str) -> torch.Tensor:
        return self.p.tokenizer(text, return_tensors="pt", add_special_tokens=False).input_ids.to(
            self.device
        )

    def _forward(self, embeds, positions, keep=0):
        out = self.m.model.language_model(
            inputs_embeds=embeds,
            position_ids=positions,
            cache=self.cache,
            use_cache=True,
            return_dict=True,
        )
        self.cache = out.cache
        if keep:
            return self.m.lm_head(out.last_hidden_state[:, -keep:, :])

    def positions(self, n: int) -> torch.Tensor:
        return (torch.arange(n, device=self.device) + self.pos).view(1, 1, n).expand(3, 1, n)

    def _rollback(self, target: int) -> None:
        remove = self.cache.get_seq_length() - target
        if remove < 0:
            raise RuntimeError("cannot restore absent tokens")
        if remove:
            self.cache.crop(-remove)

    def _stable(self, emb, positions=None):
        if positions is None:
            positions = self.positions(emb.shape[1])
        self._forward(emb, positions)
        self.tokens += emb.shape[1]
        self.pos = int(positions.max()) + 1
        if self.cache.get_seq_length() != self.tokens:
            raise RuntimeError("cache cursor mismatch")

    def _picture(self, img: Image.Image) -> Picture:
        q = self.p(text=IMAGE, images=[img], return_tensors="pt")
        grid = q["image_grid_thw"]
        ids = q["input_ids"]
        v = self.m.model.get_image_features(
            q["pixel_values"].to(self.device), grid.to(self.device), return_dict=True
        ).pooler_output[0]
        mask = ids.to(self.device) == self.m.config.image_token_id
        if int(mask.sum()) != len(v):
            raise ValueError("image placeholder mismatch")
        emb = self.m.get_input_embeddings()(ids.to(self.device))
        emb[mask] = v.to(emb.dtype)
        return Picture(emb, ids, grid)

    def frame(self, img: Image.Image) -> None:
        # Only the new frame runs the vision tower. Old images never enter the live slot.
        new = self._picture(img)
        self.history, self.current = self.current, new
        self.guess = None
        self.tokens, self.pos = self.system
        self._rollback(self.tokens)
        embeds = []
        ids = []
        grids = []

        def text(t):
            x = self.ids(t)
            embeds.append(self.m.get_input_embeddings()(x))
            ids.append(x.cpu())

        def add(pic):
            embeds.append(pic.embeddings)
            ids.append(pic.ids)
            grids.append(pic.grid)

        if self.receipts:
            text("已执行的按键记录：" + ",".join(self.receipts) + "。\n")
        if self.history is not None:
            text("上一张画面（仅供回忆）：")
            add(self.history)
            text("\n")
        text("当前画面：")
        add(self.current)
        text("\n指令：")
        seq = torch.cat(ids, dim=1)
        xyz, _ = self.m.model.get_rope_index(
            input_ids=seq,
            image_grid_thw=torch.cat(grids, dim=0),
            attention_mask=torch.ones_like(seq),
            use_audio_in_video=False,
        )
        block = torch.cat(embeds, dim=1)
        self._stable(block, xyz.to(self.device) + self.pos)

    def receipt(self, key: str) -> None:
        self.receipts.append(key)
        self._stable(self.embed("已按下" + key + "。\n下一条指令："))
        self.guess = None

    def audio(self, segment: int, pcm: np.ndarray) -> torch.Tensor:
        # Audio attention is bidirectional within the live utterance. Never freeze
        # provisional hidden states as confirmed history. Only new PCM enters the STFT.
        if segment != self.spoken:
            self.front.reset()
            self.used = 0
            self.spoken = segment
            self.guess = None
        if len(pcm) < self.used:
            raise ValueError("audio clock reversed")
        if len(pcm) > self.used:
            self.front.push(pcm[self.used :])
            self.used = len(pcm)
        encoded = self.front.encode(self.m.model.audio_tower)
        if len(encoded) != self.front.tokens or not len(encoded):
            raise RuntimeError("wrong number of audio embeddings")
        return torch.cat(
            [
                self.embed("<|audio_bos|>"),
                encoded.unsqueeze(0).to(self.m.dtype),
                self.embed("<|audio_eos|>" + END),
            ],
            dim=1,
        )

    def decide(
        self,
        segment: int,
        pcm: np.ndarray | None,
        text: str | None = None,
        *,
        diagnose: bool = False,
    ) -> dict:
        if self.current is None:
            raise RuntimeError("no active frame")
        if (pcm is None) == (text is None):
            raise ValueError("Expected exactly one of audio or text")
        tail = self.audio(segment, pcm) if text is None else self.embed(text + END)
        hint = self.guess
        # Teacher-force the previous one-token proposal for one step. Its own
        # prediction comes from the preceding position, so the hint cannot select itself.
        try:
            n = tail.shape[1]
            block = (
                tail
                if hint is None
                else torch.cat([tail, self.m.get_input_embeddings()(hint)], dim=1)
            )
            logits = self._forward(block, self.positions(block.shape[1]), 1 + int(hint is not None))
            choice = logits[:, 0].argmax(-1, keepdim=True)
            verified = None if hint is None else torch.equal(choice, hint)
            if verified:
                next_logits = logits[:, 1]
            else:
                self._rollback(self.tokens + n)
                next_logits = self._forward(
                    self.m.get_input_embeddings()(choice), self.positions(1) + n, 1
                )[:, 0]
            self.guess = choice
            result = {
                "raw": self.p.tokenizer.decode([int(choice)]),
                "terminator": self.p.tokenizer.decode([int(next_logits.argmax(-1))]),
                "verified": verified,
                "audio_tokens": self.front.tokens if text is None else 0,
                "cached": self.tokens,
            }
            if diagnose:
                result["logits"] = logits[:, 0].detach().float()
            return result
        finally:
            self._rollback(self.tokens)
            if self.cache.get_seq_length() != self.tokens:
                raise RuntimeError("uncommitted decoder tokens leaked to next observation")
