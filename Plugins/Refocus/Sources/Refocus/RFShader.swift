/// The blur kernel, as source: it is compiled when the renderer starts, so the plug-in bundle needs no `.metallib`.
///
/// For every pixel with a blur radius `r` of at least half a pixel, it averages samples on a golden-angle spiral over the
/// disc of radius `r`, in linear light so that bright lights spread as bokeh. A neighbour counts in proportion to how far
/// its own blur reaches this pixel (`saturate(coc − distance + 1)`): a sharp neighbour does not smear over a blurred
/// one. The pixel itself always counts. Pixels with a smaller radius are copied as they are.
enum RFShader {
  static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Params {
      uint width;
      uint height;
      float maxRadius;
    };

    kernel void refocusBlur(
      texture2d<float, access::read> source [[texture(0)]],
      texture2d<float, access::write> output [[texture(1)]],
      device const float *coc [[buffer(0)]],
      constant Params &params [[buffer(1)]],
      uint2 gid [[thread_position_in_grid]]
    ) {
      if (gid.x >= params.width || gid.y >= params.height) { return; }
      float radius = min(coc[gid.y * params.width + gid.x], params.maxRadius);
      float4 centre = source.read(gid);
      if (radius < 0.5) {
        output.write(float4(centre.rgb, 1.0), gid);
        return;
      }
      float3 sum = pow(centre.rgb, float3(2.2));
      float weights = 1.0;
      int count = clamp(int(radius * radius * 1.2) + 8, 8, 128);
      int2 last = int2(int(params.width) - 1, int(params.height) - 1);
      for (int k = 0; k < count; k++) {
        float angle = float(k) * 2.39996323;
        float distance = radius * sqrt((float(k) + 0.5) / float(count));
        int2 q = clamp(int2(round(float2(gid) + float2(cos(angle), sin(angle)) * distance)), int2(0), last);
        float w = saturate(min(coc[q.y * params.width + q.x], params.maxRadius) - distance + 1.0);
        if (w <= 0.0) { continue; }
        sum += w * pow(source.read(uint2(q)).rgb, float3(2.2));
        weights += w;
      }
      output.write(float4(pow(sum / weights, float3(1.0 / 2.2)), 1.0), gid);
    }
    """
}
