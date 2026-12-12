/// The layered blur kernels, as source: they are compiled when the renderer starts, so the plug-in bundle needs no
/// `.metallib`.
///
/// The picture is cut into levels by depth, and a pixel is in one level only. Levels are blurred one at a time, far to
/// near, each by the shape of the lens (a disc, or a polygon; see `RFAperture`) at its own radius, colour and cover together, and laid over what is already there: a level covers
/// what is behind it and never what is in front. A level holds only its own pixels, so none of its neighbours' colours
/// get into it; where the cover of all levels falls short of one (next to a silhouette), the result is scaled up.
///
/// The shape is summed exactly: a running sum along every row gives any stretch of a row in two reads, fractions of a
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
      float boost;    // 0…1: how much the brightest points are spread apart before the blur, and brought back after
      float catEye;
      uint originY;   // the row of the whole frame where this picture starts
      uint frameWidth;
      uint frameHeight;
    };

    static float4 premultiplied(
      texture2d<float, access::read> source, device const uchar *levels, constant Layer &layer, uint2 p
    ) {
      uint level = levels[p.y * layer.width + p.x];
      if (level < layer.low || level > layer.high) { return float4(0.0); }
      float3 colour = pow(source.read(p).rgb, float3(2.2));
      // «Lights»: above the threshold the values are spread apart, so in the average a bright point weighs far more.
      // The resolve undoes it, so a flat area (a sky, a white wall) comes out as it went in.
      float most = max(colour.r, max(colour.g, colour.b));
      if (layer.boost > 0.0 && most > 0.5) {
        float u = (most - 0.5) / 0.5;
        colour *= (0.5 + 0.5 * u / (1.0 - layer.boost * min(u, 1.0))) / most;
      }
      return float4(colour, 1.0);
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

    // Blurs the pass's levels by the lens's shape and lays them over `below` (colour times cover, and cover in w).
    kernel void layerOver(
      texture2d<float, access::read> source [[texture(0)]],
      device const uchar *levels [[buffer(0)]],
      constant Layer &layer [[buffer(1)]],
      device const float4 *rows [[buffer(2)]],
      device float4 *below [[buffer(3)]],
      device const float2 *spans [[buffer(4)]],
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
        // «Cat's eye»: away from the middle of the frame the shape moves half a step towards it and is cut by a
        // circle moved half a step away, so the spot gets narrow along the line to the middle and stays long across.
        float2 half_shift = float2(0.0);
        if (layer.catEye > 0.0) {
          float2 middle = float2(layer.frameWidth, layer.frameHeight) * 0.5;
          float2 place = float2(float(p.x) + 0.5, float(p.y + layer.originY) + 0.5) - middle;
          half_shift = 0.5 * layer.catEye * outer * place / length(middle);
        }
        for (int dy = -reach; dy <= reach; dy++) {
          int y = int(p.y) + dy;
          if (y < 0 || y >= int(layer.height)) { continue; }
          float at = float(dy) + half_shift.y;
          float whole = floor(at);
          float part = at - whole;
          int i = int(whole) + reach;
          if (i < 0 || i > 2 * reach) { continue; }
          float2 span = spans[i];
          if (part > 0.0) {
            float2 next = i < 2 * reach ? spans[i + 1] : float2(1.0, -1.0);
            if (span.x <= span.y && next.x <= next.y) {
              span = mix(span, next, part);
            } else if (part >= 0.5) {
              span = next;
            }
          }
          if (span.x > span.y) { continue; }
          span -= half_shift.x;
          if (layer.catEye > 0.0) {
            float across = float(dy) - half_shift.y;
            float square = outer * outer - across * across;
            if (square <= 0.0) { continue; }
            float half_width = sqrt(square);
            span = float2(max(span.x, half_shift.x - half_width), min(span.y, half_shift.x + half_width));
          }
          float from = max(float(p.x) + 0.5 + span.x, 0.0);
          float to = min(float(p.x) + 0.5 + span.y, float(layer.width));
          if (to <= from) { continue; }
          area += to - from;
          if (uint(y) < layer.firstRow || uint(y) >= layer.endRow) { continue; }
          device const float4 *row = rows + uint(y) * (layer.width + 1);
          sum += upTo(row, to, layer.width) - upTo(row, from, layer.width);
        }
        sum = max(sum / max(area, 1e-6), float4(0.0));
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
      float most = max(colour.r, max(colour.g, colour.b));
      if (layer.boost > 0.0 && most > 0.5) {
        float u = (most - 0.5) / 0.5;
        colour *= (0.5 + 0.5 * u / (1.0 + layer.boost * u)) / most;
      }
      output.write(float4(pow(max(colour, float3(0.0)), float3(1.0 / 2.2)), 1.0), gid);
    }
    """
}
