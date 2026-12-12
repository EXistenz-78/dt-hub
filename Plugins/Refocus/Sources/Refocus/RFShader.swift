/// The blur kernel, as source: it is compiled when the renderer starts, so the plug-in bundle needs no `.metallib`.
///
/// The radius is signed: negative is a foreground, whose blur spreads over what lies behind it, even over a sharp
/// background; positive is the focus plane and what is behind it.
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

    // How far a blurred foreground nearby can reach: the largest foreground radius (a negative one) in a square window,
    // in two passes, one along the rows and one along the columns.
    kernel void foregroundAcross(
      device const float *coc [[buffer(0)]],
      device float *out [[buffer(1)]],
      constant Params &params [[buffer(2)]],
      uint2 gid [[thread_position_in_grid]]
    ) {
      if (gid.x >= params.width || gid.y >= params.height) { return; }
      int window = int(ceil(params.maxRadius));
      float m = 0.0;
      for (int d = -window; d <= window; d++) {
        int x = clamp(int(gid.x) + d, 0, int(params.width) - 1);
        m = max(m, -clamp(coc[gid.y * params.width + x], -params.maxRadius, params.maxRadius));
      }
      out[gid.y * params.width + gid.x] = m;
    }

    kernel void foregroundDown(
      device const float *across [[buffer(0)]],
      device float *out [[buffer(1)]],
      constant Params &params [[buffer(2)]],
      uint2 gid [[thread_position_in_grid]]
    ) {
      if (gid.x >= params.width || gid.y >= params.height) { return; }
      int window = int(ceil(params.maxRadius));
      float m = 0.0;
      for (int d = -window; d <= window; d++) {
        int y = clamp(int(gid.y) + d, 0, int(params.height) - 1);
        m = max(m, across[y * params.width + gid.x]);
      }
      out[gid.y * params.width + gid.x] = m;
    }

    kernel void refocusBlur(
      texture2d<float, access::read> source [[texture(0)]],
      texture2d<float, access::write> output [[texture(1)]],
      device const float *coc [[buffer(0)]],
      constant Params &params [[buffer(1)]],
      device const float *reach [[buffer(2)]],
      uint2 gid [[thread_position_in_grid]]
    ) {
      if (gid.x >= params.width || gid.y >= params.height) { return; }
      uint index = gid.y * params.width + gid.x;
      float c = clamp(coc[index], -params.maxRadius, params.maxRadius);
      float a = abs(c);
      float4 centre = source.read(gid);
      int2 last = int2(int(params.width) - 1, int(params.height) - 1);
      float3 centreLinear = pow(centre.rgb, float3(2.2));
      // The pixel's own blur: a foreground gathers what lies behind it as far as its own radius reaches, a pixel behind
      // the focus gathers by the smaller of the two blurs, and a pixel in focus stays as it is.
      float3 base = centreLinear;
      if (a >= 0.5) {
        float3 sum = centreLinear;
        float weights = 1.0;
        int count = clamp(int(a * a * 1.2) + 8, 8, 128);
        for (int k = 0; k < count; k++) {
          float angle = float(k) * 2.39996323;
          float distance = a * sqrt((float(k) + 0.5) / float(count));
          int2 q = clamp(int2(round(float2(gid) + float2(cos(angle), sin(angle)) * distance)), int2(0), last);
          float cs = clamp(coc[q.y * params.width + q.x], -params.maxRadius, params.maxRadius);
          float w;
          if (cs < 0.0) {
            // A foreground sample reaches as far as its own blur does, whatever lies under it.
            w = saturate(-cs - distance + 1.0);
          } else if (c < 0.0) {
            // A foreground pixel sees what is behind it as far as its own blur reaches.
            w = saturate(a - distance + 1.0);
          } else {
            // Behind the focus: a neighbour counts as far as both blurs reach, so a sharp subject is not smeared.
            w = saturate(min(cs, c) - distance + 1.0);
          }
          if (w <= 0.0) { continue; }
          sum += w * pow(source.read(uint2(q)).rgb, float3(2.2));
          weights += w;
        }
        base = sum / weights;
      }
      // Then what a nearby foreground blurred more than this pixel lays over it. Each of its pixels spreads its light over
      // a disc of its own radius, so it covers this pixel with a share of 1/area of that disc: the cover is about half at
      // the foreground's edge and fades to nothing at the reach of its blur, instead of being opaque until it stops.
      float reachR = reach[index];
      if (reachR >= 0.5 && reachR > a + 0.5) {
        float3 over = float3(0.0);
        float cover = 0.0;
        int count = clamp(int(reachR * reachR * 1.2) + 8, 8, 128);
        for (int k = 0; k < count; k++) {
          float angle = float(k) * 2.39996323;
          float distance = reachR * sqrt((float(k) + 0.5) / float(count));
          int2 q = clamp(int2(round(float2(gid) + float2(cos(angle), sin(angle)) * distance)), int2(0), last);
          float cs = clamp(coc[q.y * params.width + q.x], -params.maxRadius, params.maxRadius);
          if (cs >= 0.0 || -cs <= a + 0.5) { continue; }
          float w = saturate(-cs - distance + 1.0) * (reachR * reachR) / (float(count) * max(cs * cs, 1.0));
          over += w * pow(source.read(uint2(q)).rgb, float3(2.2));
          cover += w;
        }
        if (cover > 1.0) { over /= cover; cover = 1.0; }
        base = over + (1.0 - cover) * base;
      }
      output.write(float4(pow(max(base, float3(0.0)), float3(1.0 / 2.2)), 1.0), gid);
    }
    """
}
