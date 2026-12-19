# Patch to DrawThings-Swift 2.2.0

Upstream: https://github.com/euphoriacyberware-ai/DrawThings-Swift (MIT, see LICENSE), revision e1cef4ba (2.2.0).
Examples, Assets and skills are left out; the library code is as it was except for one field.

`GenerationConfiguration` follows the schema of the server DT Hub ships (Atelier fork `0d7ed531` plus
`Server/krea2-edit.patch`): the engine's `snapback*` fields at vtable offsets 188...196 (in the generated code only:
never written, so the server keeps snapback off), then `scheduler: int = 0` at 198 and `seamless_tile: byte = 0` at 200.
`DrawThingsConfiguration.scheduler` and `.seamlessTile` reach the server. 0 is the sampler's own schedule, then 1 simple,
2 sgm_uniform, 3 normal, 4 karras, 5 exponential, 6 linear_quadratic, 7 beta. A server built before this schema reads
the two values wrongly: app and server go out together (`ConfigurationWireTests` pins the offsets).

Changed files: `Generated/config_generated.swift`, `Configuration/DrawThingsConfiguration.swift`,
`Configuration/DrawThingsConfiguration+FlatBuffer.swift`. Not added to the JSON coding.

## Ming-Image family (24 November 2026)

`ModelFamily.detect` maps `ming_image` (version string and file names) to `.zImage`. Ming-Image's final images are
4-channel ARGB tensors (its decoder is the transparent one); without a known family whose latent is not 4-channel the
client took them for an SDXL latent and drew them in wrong colours. Changed file: `Models/ModelFamily.swift`.

## Float images of the final tensors (3 December 2026)

`GenerationResult.tensors` keeps the final tensors next to the images, and
`ImageHelpers.dtTensorToFloatCGImage` turns one into a 32-bit float, extended linear sRGB image without clamping
(DT Hub saves it as a TIFF next to the PNG). Changed files: `Generation/GenerationResult.swift`,
`Transport/DrawThingsService.swift`; new: `Tensors/TensorFloatImage.swift`.
