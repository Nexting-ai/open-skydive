"""Streaming Qwen2.5-Omni Whisper features for one 16 kHz mono utterance.

Input packets and inference run in order on one owner/stream. Only the audio
already received is visible. Each features() call reproduces the valid columns
of WhisperFeatureExtractor with the checkpoint's 300 s, right-zero-padded
window. A new maximum can change the normalization of earlier columns.
"""

import numpy as np
import torch
from transformers.audio_utils import mel_filter_bank


class AudioFront:
    hop = 160
    fft = 400
    bins = 128
    max_samples = 16_000 * 300

    def __init__(self, device: str | torch.device) -> None:
        self.device = torch.device(device)
        self._window = torch.hann_window(self.fft, dtype=torch.float32, device=self.device)
        filters = mel_filter_bank(
            num_frequency_bins=self.fft // 2 + 1,
            num_mel_filters=self.bins,
            min_frequency=0.0,
            max_frequency=8000.0,
            sampling_rate=16000,
            norm="slaney",
            mel_scale="slaney",
        )
        self._bank = torch.from_numpy(filters).to(device=self.device, dtype=torch.float32).T
        self._pcm = torch.empty(
            self.max_samples + self.fft, device=self.device, dtype=torch.float32
        )
        self._raw = torch.empty(
            (self.bins, self.max_samples // self.hop), device=self.device, dtype=torch.float32
        )
        self.reset()

    def reset(self) -> None:
        """Invalidate all samples and spectral columns from the previous utterance."""
        self.samples = 0
        self.stable_frames = 0
        self.frames_computed = 0
        self._processed = 0
        self._through = 0

    @property
    def frames(self) -> int:
        return (self.samples + self.hop - 1) // self.hop

    @property
    def tokens(self) -> int:
        # Qwen's stride-2 convolution, followed by average pooling with stride 2.
        return (self.frames + 1) // 4

    def push(self, pcm: np.ndarray) -> None:
        """Append new 16 kHz samples. No transcription, endpoint or future input."""
        if not isinstance(pcm, np.ndarray) or pcm.ndim != 1 or pcm.dtype != np.float32:
            raise TypeError("expected a one-dimensional float32 NumPy PCM packet")
        end = self.samples + len(pcm)
        if end > self.max_samples:
            raise ValueError("Qwen2.5-Omni audio exceeds 300 s. Start a new audio block.")
        if not np.isfinite(pcm).all():
            raise ValueError("non-finite PCM")
        if not len(pcm):
            return
        start = self.fft // 2 + self.samples
        batch = np.ascontiguousarray(pcm) if pcm.flags.writeable else pcm.copy()
        self._pcm[start : start + len(batch)].copy_(torch.from_numpy(batch), non_blocking=True)
        self.samples = end

    def _update(self) -> None:
        # j-th centered frame reads [j*hop-half, j*hop+half). Extra columns
        # after the validity mask may still affect Whisper's global log floor.
        n, h, half = self.samples, self.hop, self.fft // 2
        first = self.stable_frames
        through = min((n + half + h - 1) // h, self.max_samples // h)
        right = (through - 1) * h + half
        self._pcm[half + n : half + min(right, self.max_samples)].zero_()
        if first * h < half:
            self._pcm[:half].copy_(self._pcm[half + 1 : 2 * half + 1].flip(0))
        if right > self.max_samples:
            # The last valid center can overlap the end of the 300 s window.
            edge = half + self.max_samples
            size = right - self.max_samples
            self._pcm[edge : edge + size].copy_(self._pcm[edge - size - 1 : edge - 1].flip(0))

        patch = self._pcm[first * h : half + right]
        spec = torch.stft(
            patch, self.fft, h, window=self._window, center=False, return_complex=True
        )
        power = spec.abs().square().contiguous()
        mel = (self._bank @ power).clamp_min_(1e-10).log10_()
        self._raw[:, first:through].copy_(mel)
        self.frames_computed += through - first
        self.stable_frames = 0 if n <= half else (n - half) // h + 1
        self._through = through
        self._processed = n

    def features(self) -> tuple[torch.Tensor, torch.Tensor]:
        """Return (float32 [1,128,T], int64 [1,T]); wait for tokens > 0 before inference."""
        if not self.samples:
            raise ValueError("no PCM received")
        with torch.autocast(device_type=self.device.type, enabled=False):
            if self.samples != self._processed:
                self._update()
            raw = self._raw[:, : self.frames]
            floor = self._raw[:, : self._through].amax() - 8.0
            x = torch.maximum(raw, floor).add_(4.0).mul_(0.25)
            mask = torch.ones((1, self.frames), dtype=torch.long, device=self.device)
            return x.unsqueeze(0), mask

    def encode(self, tower, *, packed: bool = True) -> torch.Tensor:
        """Run the stock Qwen2.5-Omni audio layers on the valid prefix.

        For eager/SDPA, each stock attention layer splits Q, K and V using
        lengths.tolist(). Keep these lengths on the CPU so the split cannot
        force three GPU synchronizations per layer. Other attention backends
        use the default tower path. No changes to global attention settings.
        """
        if not self.tokens:
            raise ValueError("not enough PCM for a Qwen audio token")
        x, mask = self.features()
        extra = {}
        if packed and tower.config._attn_implementation in ("eager", "sdpa"):
            # One audio clip, consecutive full chunks and at most one short tail.
            # Only the final chunk has padding, so valid indices are contiguous.
            width = 2 * tower.n_window
            lengths = [min(width, self.frames - i) for i in range(0, self.frames, width)]
            cpu_lengths = torch.tensor(lengths, dtype=torch.long, device="cpu")
            bounds = torch.nn.functional.pad(((cpu_lengths + 1) // 2).cumsum(0), (1, 0))
            padded = torch.nn.utils.rnn.pad_sequence(
                x[0].T.split(lengths), batch_first=True
            ).transpose(1, 2)
            extra = {
                "padded_feature": padded,
                "chunk_lengths": cpu_lengths.to(self.device, non_blocking=True),
                "valid_indices": torch.arange((self.frames + 1) // 2, device=self.device),
                "pool_indices": torch.arange(self.tokens, device=self.device) * 2,
                "cu_seqlens": bounds.to(torch.int32),
            }
        result = tower(x[0], feature_lens=mask.sum(1), return_dict=True, **extra).last_hidden_state
        if result.shape[0] != self.tokens:
            raise RuntimeError("audio tower output length disagrees with Qwen audio placeholders")
        return result
