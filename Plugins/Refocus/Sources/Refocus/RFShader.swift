/// The layered blur kernels, as source: they are compiled when the renderer starts, so the plug-in bundle needs no
/// `.metallib`.
///
/// The picture is cut into levels by depth, and a pixel is in one level only. Levels are blurred one at a time, far to
/// near, each by a disc of its own radius, colour and cover together, and laid over what is already there: a level covers
/// what is behind it and never what is in front. A level holds only its own pixels, so none of its neighbours' colours
/// get into it; where the cover of all levels falls short of one (next to a silhouette), the result is scaled up.
///
/// The disc is summed exactly: a running sum along every row gives any stretch of a row in two reads, fractions of a
/// pixel included, so the cost grows with the radius and not with its square, and there is no sampling grain.
enum RFShader {
  static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Layer {
      uint width;
      uint height;
      uint low;       // the levels blurred in this pass, both ends included
      uint high;
      float radius;
      uint left;      // the pixels this pass can reach
      uint top;
      uint firstRow;  // the rows that hold these levels
      uint endRow;
    };

    static float4 premultiplied(
      texture2d<float, access::read> source, device const uchar *levels, constant Layer &layer, uint2 p
    ) {
      uint level = levels[p.y * layer.width + p.x];
      if (level < layer.low || level > layer.high) { return float4(0.0); }
      return float4(pow(source.read(p).rgb, float3(2.2)), 1.0);
    }

    // Running sums along the rows: entry x of a row is the sum of the pixels before x.
    kernel void layerRows(
      texture2d<float, access::read> source [[texture(0)]],
      device const uchar *levels [[buffer(0)]],
      constant Layer &layer [[buffer(1)]],
      device float4 *rows [[buffer(2)]],
      uint row [[thread_position_in_grid]]
    ) {
      uint y = layer.firstRow + row;
      device float4 *out = rows + y * (layer.width + 1);
      float4 sum = float4(0.0);
      out[0] = sum;
      for (uint x = 0; x < layer.width; x++) {
        sum += premultiplied(source, levels, layer, uint2(x, y));
        out[x + 1] = sum;
      }
    }

    // The sum of a row from its start to the point `t`, fractions of a pixel included.
    static float4 upTo(device const float4 *row, float t, uint width) {
      uint whole = min(uint(t), width - 1);
      return mix(row[whole], row[whole + 1], t - float(whole));
    }

    // Blurs the pass's levels by its disc and lays them over `below` (colour times cover, and cover in w).
    kernel void layerOver(
      texture2d<float, access::read> source [[texture(0)]],
      device const uchar *levels [[buffer(0)]],
      constant Layer &layer [[buffer(1)]],
      device const float4 *rows [[buffer(2)]],
      device float4 *below [[buffer(3)]],
      uint2 gid [[thread_position_in_grid]]
    ) {
      uint2 p = gid + uint2(layer.left, layer.top);
      float4 sum = float4(0.0);
      if (layer.radius < 0.5) {
        sum = premultiplied(source, levels, layer, p);
      } else {
        float area = 0.0;
        float outer = layer.radius + 0.5;
        int reach = int(ceil(outer));
        for (int dy = -reach; dy <= reach; dy++) {
          int y = int(p.y) + dy;
          if (y < 0 || y >= int(layer.height)) { continue; }
          float square = outer * outer - float(dy * dy);
          if (square <= 0.25) { continue; }
          float half_width = sqrt(square) - 0.5;
          float from = max(float(p.x) - half_width, 0.0);
          float to = min(float(p.x) + 1.0 + half_width, float(layer.width));
          area += to - from;
          if (uint(y) < layer.firstRow || uint(y) >= layer.endRow) { continue; }
          device const float4 *row = rows + uint(y) * (layer.width + 1);
          sum += upTo(row, to, layer.width) - upTo(row, from, layer.width);
        }
        sum = max(sum / area, float4(0.0));
      }
      uint index = p.y * layer.width + p.x;
      below[index] = sum + below[index] * (1.0 - min(sum.w, 1.0));
    }

    kernel void layerResolve(
      texture2d<float, access::write> output [[texture(1)]],
      device const float4 *below [[buffer(3)]],
      constant Layer &layer [[buffer(1)]],
      uint2 gid [[thread_position_in_grid]]
    ) {
      float4 all = below[gid.y * layer.width + gid.x];
      float3 colour = all.rgb / max(all.w, 1e-6);
      output.write(float4(pow(max(colour, float3(0.0)), float3(1.0 / 2.2)), 1.0), gid);
    }
    """
}
