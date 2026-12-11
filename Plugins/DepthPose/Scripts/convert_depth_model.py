#!/usr/bin/env python3
"""Converts Depth Anything 3 Mono Large to the Core ML package the Depth & Pose plug-in uses.

    uv venv --python 3.12 env && source env/bin/activate
    uv pip install -r requirements-convert.txt
    git clone https://github.com/ByteDance-Seed/Depth-Anything-3 da3 && git -C da3 checkout COMMIT
    hf download depth-anything/DA3MONO-LARGE config.json model.safetensors --local-dir weights
    python convert_depth_model.py OUT_DIR da3 weights

COMMIT: 3d835ec (the one the published files were made from).

Writes OUT_DIR/DepthAnything3MonoLargeF16.mlpackage: five functions with shared weights, one per picture shape
(`square` 896x896, `landscape` 1036x784, `portrait` 784x1036, `wide` 1036x588, `tall` 588x1036), input `image` (RGB),
output `depth` (a grey picture, 0..1 stretched per picture, near is bright, sky black). Then prints the size and SHA-256
of the three files, which `DPModelManifest` (Sources/DepthPose/DPModelStore.swift) repeats, and copies them under the
flat names a GitHub release needs (the two small files carry fresh identifiers on every run).

The plug-in STRETCHES a picture to the nearest of these shapes instead of adding black borders: this model reads black
borders as very near objects and the whole map goes wrong, while a stretch changes next to nothing.

Why it is not a plain `ct.convert`:
- Core ML has no bicubic upsample, which Dinov2 uses to fit its position embedding to the picture size. For one fixed
  size that embedding is a constant, so it is kept from a real call and handed back as a constant.
- The ImageNet normalisation sits inside the model, so the input is a plain 0..255 image.
- The model gives distance and a sky score; the grey picture (nearness, sky set to the far end) is made inside it, so
  the app reads it like any depth model.

The weights are Apache-2.0 (ByteDance, https://github.com/ByteDance-Seed/Depth-Anything-3).
"""
import hashlib
import json
import shutil
import sys
from pathlib import Path

import coremltools as ct
import torch
from coremltools.models.utils import MultiFunctionDescriptor, save_multifunction
from safetensors.torch import load_file

NAME = "DepthAnything3MonoLargeF16"
SHAPES = {  # (height, width), multiples of 14; CoreMLDepthModel.shapes repeats them
    "square": (896, 896),
    "landscape": (784, 1036),
    "portrait": (1036, 784),
    "wide": (588, 1036),
    "tall": (1036, 588),
}


def load(weights):
    from depth_anything_3.cfg import create_object
    from omegaconf import OmegaConf

    config = json.loads((weights / "config.json").read_text())
    net = create_object(OmegaConf.create(config["config"]))
    state = {k.removeprefix("model."): v for k, v in load_file(str(weights / "model.safetensors")).items()}
    net.load_state_dict(state)
    return net.eval()


class Wrapped(torch.nn.Module):
    """0..1 RGB in; ImageNet normalisation inside; nearness stretched to 0..1 out."""

    def __init__(self, net, height, width):
        super().__init__()
        self.net, self.height, self.width = net, height, width
        self.register_buffer("mean", torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1))

    def forward(self, x):
        views = ((x - self.mean) / self.std)[:, None]
        features = self.net.backbone(views, cam_token=None, export_feat_layers=[], ref_view_strategy="saddle_balanced")[0]
        out = self.net.head(features, self.height, self.width, patch_start_idx=0)
        near = (out["sky"] < 0.3).float() / torch.clamp(out["depth"], min=1e-4)
        near = near.reshape(1, 1, self.height, self.width)
        low = near.amin(dim=(1, 2, 3), keepdim=True)
        high = near.amax(dim=(1, 2, 3), keepdim=True)
        return (near - low) / (high - low + 1e-6)


def convert(weights, height, width, out):
    net = load(weights)
    wrapped = Wrapped(net, height, width).eval()
    example = torch.rand(1, 3, height, width)
    vit = net.backbone.pretrained
    real, kept = vit.interpolate_pos_encoding, []

    def record(tokens, w, h):
        kept.append(real(tokens, w, h).detach().clone())
        return kept[-1]

    vit.interpolate_pos_encoding = record
    with torch.no_grad():
        wrapped(example)
    constant = kept[0]
    vit.interpolate_pos_encoding = lambda tokens, w, h: constant
    with torch.no_grad():
        traced = torch.jit.trace(wrapped, example, strict=False, check_trace=False)
    ml = ct.convert(
        traced,
        inputs=[ct.ImageType(name="image", shape=(1, 3, height, width), scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
        outputs=[ct.ImageType(name="depth", color_layout=ct.colorlayout.GRAYSCALE_FLOAT16)],
        convert_to="mlprogram",
        compute_precision=ct.precision.FLOAT16,
        minimum_deployment_target=ct.target.macOS15,
        skip_model_load=True,
    )
    ml.save(str(out))


def main():
    out_dir, source, weights = (Path(a) for a in sys.argv[1:4])
    sys.path.insert(0, str(source / "src"))
    out_dir.mkdir(parents=True, exist_ok=True)
    parts = {}
    for function, (height, width) in SHAPES.items():
        path = out_dir / f"{function}.mlpackage"
        convert(weights, height, width, path)
        parts[function] = path
    descriptor = MultiFunctionDescriptor()
    for function, path in parts.items():
        descriptor.add_function(str(path), src_function_name="main", target_function_name=function)
    descriptor.default_function_name = "square"
    package = out_dir / f"{NAME}.mlpackage"
    if package.exists():
        shutil.rmtree(package)
    save_multifunction(descriptor, str(package))
    for path in parts.values():
        shutil.rmtree(path)

    files = {
        f"{NAME}-Manifest.json": package / "Manifest.json",
        f"{NAME}-model.mlmodel": package / "Data/com.apple.CoreML/model.mlmodel",
        f"{NAME}-weight.bin": package / "Data/com.apple.CoreML/weights/weight.bin",
    }
    release = out_dir / "release-files"
    release.mkdir(exist_ok=True)
    for asset, original in files.items():
        shutil.copy(original, release / asset)
        digest = hashlib.sha256(original.read_bytes()).hexdigest()
        print(f"FILE {asset} {original.stat().st_size} {digest}")
    print("package:", package, "\nrelease files:", release)


if __name__ == "__main__":
    main()
