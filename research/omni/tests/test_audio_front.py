"""Offline CPU differential tests for native PCM. No transcripts, labels, GPU or network."""

import unittest
from importlib.util import find_spec

if any(find_spec(name) is None for name in ("numpy", "torch", "PIL", "transformers")):
    raise unittest.SkipTest("Install openskydive-omni[inference] to run PCM tests")


import numpy as np
import torch
from transformers import WhisperFeatureExtractor
from transformers.models.qwen2_5_omni.modeling_qwen2_5_omni import (
    Qwen2_5OmniAudioEncoder,
    Qwen2_5OmniAudioEncoderConfig,
)
from transformers.models.qwen2_5_omni.processing_qwen2_5_omni import (
    _get_feat_extract_output_lengths,
)

from openskydive_omni.audio_front import AudioFront


def clips():
    """Generated signals exercise silence, tone changes and nonstationary volume."""
    rng = np.random.default_rng(27182)
    yield np.zeros(16_000, dtype=np.float32)
    t = np.arange(64_000) / 16_000
    yield (0.3 * np.sin(2 * np.pi * (170 * t + 250 * t**2))).astype(np.float32)
    burst = rng.uniform(-1, 1, size=48_000).astype(np.float32)
    burst[::3] = 0
    burst[15999:35001] = 0
    yield burst


class AudioFrontTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.addClassCleanup(torch.set_num_threads, torch.get_num_threads())
        torch.set_num_threads(1)
        cls.reference = WhisperFeatureExtractor(
            sampling_rate=16000,
            feature_size=128,
            n_fft=400,
            hop_length=160,
            chunk_length=300,
            return_attention_mask=True,
        )

    def compare(self, front, x, *, limit=None):
        # Right pad to an aligned zero region beyond all nonzero STFT columns.
        # The full-recording comparisons also test the exact 300 s HF default.
        ref = self.reference(
            x,
            sampling_rate=16000,
            return_tensors="pt",
            return_attention_mask=True,
            padding="max_length",
            max_length=limit,
        )
        expected = ref.attention_mask.sum().item()
        a, mask = front.features()
        self.assertEqual((a.shape, a.dtype), ((1, 128, expected), torch.float32))
        self.assertEqual((mask.shape, mask.dtype), ((1, expected), torch.long))
        self.assertEqual(front.tokens, int(_get_feat_extract_output_lengths(expected)))
        self.assertTrue(torch.equal(mask, ref.attention_mask[:, :expected]))
        torch.testing.assert_close(a, ref.input_features[:, :, :expected], rtol=0, atol=2e-5)

    def test_replay_20ms_and_prefix(self):
        front = AudioFront("cpu")
        for x in clips():
            front.reset()
            for i in range(0, len(x), 320):
                front.push(x[i : i + 320])
                front.features()
                if (i // 320) % 29 == 0:
                    self.compare(front, x[: front.samples], limit=front.samples + 640)
            self.compare(front, x)
            # Bound on new FFTs plus at most three boundary frames per update.
            self.assertLessEqual(front.frames_computed, front.frames + 3 * ((len(x) + 319) // 320))
            total = front.frames_computed
            front.features()
            self.assertEqual(total, front.frames_computed)

    def test_boundaries_and_floor(self):
        front = AudioFront("cpu")
        x = np.random.default_rng(818).uniform(-0.6, 0.6, 18025).astype(np.float32)
        x[:5000] *= 0.00001
        for n in [
            1,
            159,
            160,
            161,
            199,
            200,
            201,
            319,
            320,
            321,
            399,
            400,
            401,
            640,
            1111,
            4000,
            4999,
            5000,
            5001,
            5409,
            11458,
            len(x),
        ]:
            front.push(x[front.samples : n])
            self.compare(front, x[:n], limit=((n + 799) // 160) * 160)
            if n == 4000:
                quiet, _ = front.features()
                saved = quiet.clone()
        torch.testing.assert_close(quiet, saved, atol=0, rtol=0)
        self.assertFalse(torch.equal(quiet[:, :, :10], front.features()[0][:, :, :10]))

    def test_reset_and_packet_ownership(self):
        front = AudioFront("cpu")
        x = np.random.default_rng(8).standard_normal(10240).astype(np.float32)
        front.push(x)
        front.features()
        front.reset()
        with self.assertRaises(ValueError):
            front.features()
        new = x[:640].copy()
        front.push(new)
        new.fill(0)
        self.compare(front, x[:640], limit=1280)
        front.reset()
        front.push(new)
        self.compare(front, new, limit=1280)

    def test_reflect_at_maximum_length(self):
        class ShortWindow(AudioFront):
            max_samples = 3200

        x = np.random.default_rng(77).standard_normal(3200).astype(np.float32)
        front = ShortWindow("cpu")
        for n in [3000, 3159, 3160, 3161, 3199, 3200]:
            front.push(x[front.samples : n])
            self.compare(front, x[:n], limit=front.max_samples)
        with self.assertRaises(ValueError):
            front.push(x[:1])
        self.compare(front, x, limit=front.max_samples)

    def test_reject_bad_packets(self):
        front = AudioFront("cpu")
        for x in [
            np.zeros((2, 160), np.float32),
            np.ones(5, np.int16),
            np.array([float("nan")], np.float32),
            np.array([np.inf], np.float32),
        ]:
            with self.assertRaises((TypeError, ValueError)):
                front.push(x)
        self.assertEqual(front.samples, 0)
        front.push(np.zeros(320, np.float32))
        self.assertEqual(front.tokens, 0)
        with self.assertRaises(ValueError):
            front.encode(None)

    @torch.inference_mode()
    def test_packed_and_native_audio_tower(self):
        x = np.concatenate(list(clips()))
        for attention in ("sdpa", "eager"):
            with torch.random.fork_rng(devices=[]):
                torch.manual_seed(3441)
                config = Qwen2_5OmniAudioEncoderConfig(
                    d_model=32,
                    encoder_layers=2,
                    encoder_ffn_dim=64,
                    encoder_attention_heads=4,
                    output_dim=32,
                    attn_implementation=attention,
                )
                tower = Qwen2_5OmniAudioEncoder(config).eval()
            self.assertEqual(tower.config._attn_implementation, attention)
            front = AudioFront("cpu")
            for frames in (3, 4, 5, 6, 199, 200, 201, 202, 215, 356, 399, 400, 401, 550, 600, 633):
                front.push(x[front.samples : frames * 160])
                fast = front.encode(tower)
                native = front.encode(tower, packed=False)
                self.assertEqual(fast.shape, (front.tokens, 32))
                torch.testing.assert_close(fast, native, atol=0, rtol=0)


if __name__ == "__main__":
    torch.set_num_threads(1)
    unittest.main(verbosity=2)
