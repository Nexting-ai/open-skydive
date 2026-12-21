"""Check the pinned Linux environment and BF16 operations without any model downloads."""

import json
import os
import platform
import sys
from importlib.metadata import version
from pathlib import Path


def check_runtime() -> None:
    os.environ.update(
        HF_HUB_OFFLINE="1",
        HF_HUB_DISABLE_TELEMETRY="1",
        TOKENIZERS_PARALLELISM="false",
        USE_HUB_KERNELS="0",
    )
    if sys.version_info[:3] != (3, 11, 14) or (platform.system(), platform.machine()) != (
        "Linux",
        "x86_64",
    ):
        raise SystemExit("Expected CPython 3.11.14 on Linux x86_64")
    for wheel in json.loads(Path(__file__).with_name("wheels.json").read_bytes()):
        name, expected = wheel["requirement"].split("==")
        if version(name) != expected:
            raise RuntimeError(f"unexpected version of {name}")


def check_cuda() -> None:
    import sherpa_onnx
    import torch
    import torchvision
    from PIL import Image
    from transformers import (
        AutoProcessor,
        Qwen2_5OmniThinkerConfig,
        Qwen2_5OmniThinkerForConditionalGeneration,
    )

    if not all(
        (
            AutoProcessor.from_pretrained,
            Qwen2_5OmniThinkerConfig.from_pretrained,
            Qwen2_5OmniThinkerForConditionalGeneration.from_pretrained,
            "PNG" in Image.registered_extensions().values(),
        )
    ):
        raise RuntimeError("Expected Qwen2.5-Omni and PNG support")
    if torch.version.cuda != "12.8" or torch.cuda.device_count() != 1:
        raise RuntimeError("Expected CUDA 12.8 runtime and one visible GPU")
    device = torch.cuda.get_device_properties(0)
    if "H200" not in device.name or device.major != 9 or not torch.cuda.is_bf16_supported():
        raise RuntimeError("Expected NVIDIA H200 with native BF16")
    if not torchvision.extension._has_ops() or not sherpa_onnx.OnlineRecognizer.from_transducer:
        raise RuntimeError("Missing native torchvision or ASR support")

    with torch.inference_mode():
        x = torch.ones((1, 4, 256, 128), dtype=torch.bfloat16, device="cuda")
        y = torch.nn.functional.scaled_dot_product_attention(x, x, x, is_causal=True)
        z = y @ x.transpose(-1, -2)
        if not torch.allclose(z.float(), torch.full_like(z.float(), 128), atol=1.0):
            raise RuntimeError("BF16 attention smoke failed")
        torch.cuda.synchronize()
    print(
        json.dumps(
            {
                "device": device.name,
                "torch": torch.__version__,
                "cuda": torch.version.cuda,
                "bf16_smoke": True,
                "cuda_free_bytes": torch.cuda.mem_get_info()[0],
            }
        )
    )


if __name__ == "__main__":
    check_runtime()
    check_cuda()
