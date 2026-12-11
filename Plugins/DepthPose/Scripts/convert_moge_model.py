#!/usr/bin/env python3
"""Converts MoGe-3 ViT-L to the Core ML package the Depth & Pose plug-in uses for normals (and, if chosen, depth).

    uv venv --python 3.12 env && source env/bin/activate
    uv pip install -r requirements-convert.txt
    git clone https://github.com/microsoft/MoGe && git -C MoGe checkout 74fbce0
    # model.pt from https://huggingface.co/microsoft/moge-3-vitl
    python convert_moge_model.py MoGe model.pt OUT_DIR

Writes OUT_DIR/MoGe3ViTLF16.mlpackage: three functions with shared weights, `landscape` (input 966x728), `portrait`
(728x966) and `square` (840x840), about 3600 tokens, the most the model was trained for, input `image` (RGB). Outputs:
- `normal`: a picture, x right = red, y up = green, z to the viewer = blue;
- `points`: Float32 1x3xHxW, the affine point map (x, y, z); z lacks a shift, which the app solves when it needs depth;
- `mask`: Float32 1x1xHxW, 0..1, where the geometry is valid;
- `metric_scale`: one number.
Then prints the size and SHA-256 of the three files, which `DPModelManifest` (Sources/DepthPose/DPModelStore.swift)
repeats, and copies them under the flat names a GitHub release needs.

Why it is not a plain `ct.convert`:
- MoGe-3's sparse 3D refiner needs libraries that macOS does not have and operations Core ML does not have: it is left
  out (replaced by an empty module before the import). Normals do not go through it; depth is coarser on thin things.
- Core ML has no bicubic upsample: for a fixed size the position embedding is a constant, computed once with the real
  function (`interpolate_pos_encoding(tokens, height, width)`) and handed back.
- The coordinate grids are plain constant tensors (as parameters the converted model gave wrong normals).
- The model is not loaded after conversion: the Neural Engine compiler can hang on it. The app runs it on CPU + GPU.

Licences (MoGe by Microsoft, https://github.com/microsoft/MoGe): the code is MIT and the DINOv2 code inside it Apache-2.0
(Meta); the weights are CC BY-NC-SA 4.0, non-commercial use only, and so is the converted package.
"""
import hashlib
import shutil
import sys
import types
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
import torch.nn.functional as F
from coremltools.models.utils import MultiFunctionDescriptor, save_multifunction

NAME = "MoGe3ViTLF16"
SHAPES = {"landscape": (728, 966), "portrait": (966, 728), "square": (840, 840)}  # (height, width), multiples of 14


def load_class(repo):
    """The MoGe-3 class, with the sparse refiner replaced by an empty module."""
    sys.path.insert(0, str(repo))
    stub = types.ModuleType("moge.model.modules.sparse_unet")

    class Sparse3DUNet(torch.nn.Module):
        def __init__(self, *args, **kwargs):
            super().__init__()

    stub.Sparse3DUNet = Sparse3DUNet
    sys.modules["moge.model.modules.sparse_unet"] = stub
    from moge.model.v3 import MoGeModel

    return MoGeModel


class Dense(torch.nn.Module):
    """0..1 RGB in; every dense head out."""

    def __init__(self, model, height, width):
        super().__init__()
        from moge.utils.geometry_torch import normalized_view_plane_uv

        self.m, self.rows, self.cols = model, height // 14, width // 14
        self.size = (height, width)
        self.register_buffer("flip", torch.tensor([1.0, -1.0, -1.0]).view(1, 3, 1, 1))
        self.uv = [
            normalized_view_plane_uv(width=self.cols * 2**level, height=self.rows * 2**level, aspect_ratio=width / height)
            .permute(2, 0, 1).unsqueeze(0).contiguous()
            for level in range(5)
        ]

    def forward(self, x):
        encoder = self.m.encoder
        z = (x - encoder.image_mean) / encoder.image_std
        features = encoder.backbone.get_intermediate_layers(z, n=encoder.intermediate_layers, return_class_token=True)
        y = None
        for projection, (feature, _) in zip(encoder.output_projections, features):
            p = projection(feature.permute(0, 2, 1).reshape(1, -1, self.rows, self.cols))
            y = p if y is None else y + p
        neck = self.m.neck([torch.cat([y, self.uv[0]], 1), self.uv[1], self.uv[2], self.uv[3], self.uv[4]])

        def up(t):
            return F.interpolate(t, self.size, mode="bilinear", align_corners=False)

        normal = up(self.m.normal_head(neck)[-1])
        normal = normal / (normal * normal).sum(dim=1, keepdim=True).clamp_min(1e-12).sqrt()
        coord = up(self.m.points_head(neck)[-1])
        depth = torch.exp(coord[:, 2:3])
        points = torch.cat([coord[:, 0:2] * depth, depth], 1)
        mask = torch.sigmoid(up(self.m.mask_head(neck)[-1]))
        scale = torch.exp(self.m.scale_head(features[-1][1])).reshape(1)
        return ((normal * self.flip) * 0.5 + 0.5) * 255.0, points, mask, scale


def convert(model_class, weights, height, width, out):
    model = model_class.from_pretrained(str(weights)).eval()
    backbone = model.encoder.backbone
    with torch.no_grad():
        tokens = backbone.patch_embed(torch.rand(1, 3, height, width))
        full = torch.cat([backbone.cls_token.expand(1, -1, -1), tokens], dim=1)
        constant = backbone.interpolate_pos_encoding(full, height, width).detach().clone()
    backbone.interpolate_pos_encoding = lambda x, h, w: constant
    wrapped = Dense(model, height, width).eval()
    with torch.no_grad():
        traced = torch.jit.trace(wrapped, torch.rand(1, 3, height, width), strict=False)
    ml = ct.convert(
        traced,
        inputs=[ct.ImageType(name="image", shape=(1, 3, height, width), scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
        outputs=[ct.ImageType(name="normal", color_layout=ct.colorlayout.RGB)]
        + [ct.TensorType(name=name, dtype=np.float32) for name in ("points", "mask", "metric_scale")],
        convert_to="mlprogram",
        compute_precision=ct.precision.FLOAT16,
        minimum_deployment_target=ct.target.macOS15,
        skip_model_load=True,
    )
    ml.save(str(out))


def main():
    repo, weights, out_dir = Path(sys.argv[1]).resolve(), Path(sys.argv[2]), Path(sys.argv[3])
    out_dir.mkdir(parents=True, exist_ok=True)
    model_class = load_class(repo)
    parts = {}
    for function, (height, width) in SHAPES.items():
        path = out_dir / f"{function}.mlpackage"
        convert(model_class, weights, height, width, path)
        parts[function] = path
    descriptor = MultiFunctionDescriptor()
    for function, path in parts.items():
        descriptor.add_function(str(path), src_function_name="main", target_function_name=function)
    descriptor.default_function_name = "landscape"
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
    for asset, source in files.items():
        shutil.copy(source, release / asset)
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        print(f"{asset} {source.stat().st_size} {digest}")
    print("package:", package, "\nrelease files:", release)


if __name__ == "__main__":
    main()
