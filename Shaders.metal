#include <metal_stdlib>
using namespace metal;

struct PreviewUniforms {
    float3 camForward;
    float3 camRight;
    float3 camUp;
    float tanHalfFov;
    int mode; // 0 = equirectangular, 1 = cubemap
};

struct PatchUniforms {
    float3 camForward;
    float3 camRight;
    float3 camUp;
    float tanHalfFov;
    int srcWidth;
    int srcHeight;
    int dstWidth;
    int dstHeight;
    int is16Bit;
    int cubeLayout; // 0 = equi, 1 = 6 faces, 2 = 6x1 strip, 3 = 1x6 strip, 4 = 4x3 cross, 5 = 3x4 cross
    int faceSize;
    int targetFace; // -1 = all/equi, 0..5 = specific cubeface
    float featherWidth;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut fullscreenVertex(uint vid [[vertex_id]]) {
    const float2 pos[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    const float2 tex[4] = {
        float2(0.0, 1.0),
        float2(1.0, 1.0),
        float2(0.0, 0.0),
        float2(1.0, 0.0)
    };
    VertexOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = tex[vid];
    return out;
}

inline float2 dirToEquiUV(float3 d) {
    float lon = atan2(d.x, d.z);
    float lat = asin(clamp(d.y, -1.0f, 1.0f));
    float u = lon / (2.0f * M_PI_F) + 0.5f;
    float v = 0.5f - lat / M_PI_F;
    return float2(u, v);
}

inline float3 equiUVToDir(float2 uv) {
    float lon = (uv.x - 0.5f) * 2.0f * M_PI_F;
    float lat = (0.5f - uv.y) * M_PI_F;
    float cl = cos(lat);
    return float3(cl * sin(lon), sin(lat), cl * cos(lon));
}

// Faces: 0=Front(+Z), 1=Right(+X), 2=Back(-Z), 3=Left(-X), 4=Up(+Y), 5=Down(-Y)
inline void dirToCubeFaceUV(float3 d, thread int &face, thread float2 &uv) {
    float ax = abs(d.x);
    float ay = abs(d.y);
    float az = abs(d.z);
    float s = 0.0f;
    float t = 0.0f;

    if (az >= ax && az >= ay) {
        if (d.z >= 0.0f) {
            face = 0;
            s = d.x / az;
            t = d.y / az;
        } else {
            face = 2;
            s = -d.x / az;
            t = d.y / az;
        }
    } else if (ax >= ay && ax >= az) {
        if (d.x >= 0.0f) {
            face = 1;
            s = -d.z / ax;
            t = d.y / ax;
        } else {
            face = 3;
            s = d.z / ax;
            t = d.y / ax;
        }
    } else {
        if (d.y >= 0.0f) {
            face = 4;
            s = d.x / ay;
            t = -d.z / ay;
        } else {
            face = 5;
            s = d.x / ay;
            t = d.z / ay;
        }
    }
    uv = float2(0.5f * (s + 1.0f), 0.5f * (1.0f - t));
}

inline float3 cubeFaceUVToDir(int face, float2 uv) {
    float s = 2.0f * uv.x - 1.0f;
    float t = 1.0f - 2.0f * uv.y;
    float3 d;
    switch (face) {
        case 0: d = float3( s,  t,  1.0f); break;
        case 1: d = float3( 1.0f,  t, -s); break;
        case 2: d = float3(-s,  t, -1.0f); break;
        case 3: d = float3(-1.0f,  t,  s); break;
        case 4: d = float3( s,  1.0f, -t); break;
        default: d = float3( s, -1.0f,  t); break;
    }
    return normalize(d);
}

fragment float4 previewFragment(
    VertexOut in [[stage_in]],
    texture2d<float, access::sample> equiTex [[texture(0)]],
    texturecube<float, access::sample> cubeTex [[texture(1)]],
    constant PreviewUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(coord::normalized, address::repeat, filter::linear);
    constexpr sampler sClamp(coord::normalized, address::clamp_to_edge, filter::linear);

    float nx = 2.0f * in.uv.x - 1.0f;
    float ny = 1.0f - 2.0f * in.uv.y;
    float3 dir = normalize(u.camForward + (nx * u.tanHalfFov) * u.camRight + (ny * u.tanHalfFov) * u.camUp);

    float4 col;
    if (u.mode == 0) {
        float2 euv = dirToEquiUV(dir);
        float4 c1 = equiTex.sample(s, euv);
        col = float4(c1.rgb, 1.0f);
    } else {
        // Metal texturecube uses left-handed (+Z into screen); map our right-handed world dir
        float3 cubeDir = float3(dir.x, dir.y, dir.z);
        col = float4(cubeTex.sample(sClamp, cubeDir).rgb, 1.0f);
    }

    return col;
}

inline float lanczos3(float x) {
    x = abs(x);
    if (x < 1e-6f) return 1.0f;
    if (x >= 3.0f) return 0.0f;
    float px = M_PI_F * x;
    float px3 = px / 3.0f;
    return (sin(px) / px) * (sin(px3) / px3);
}

inline float4 readPixel(const device uchar4 *buf8, const device ushort4 *buf16, int idx, int is16Bit) {
    if (is16Bit != 0) {
        return float4(buf16[idx]) / 65535.0f;
    } else {
        return float4(buf8[idx]) / 255.0f;
    }
}

inline void writePixel(device uchar4 *buf8, device ushort4 *buf16, int idx, float4 val, int is16Bit) {
    float4 c = clamp(val, 0.0f, 1.0f);
    if (is16Bit != 0) {
        buf16[idx] = ushort4(round(c * 65535.0f));
    } else {
        buf8[idx] = uchar4(round(c * 255.0f));
    }
}

inline int2 cubeFacePixelOffset(int face, int layout, int faceSize) {
    if (layout == 1) {
        // 6 stacked faces in buffer: face * faceSize vertically
        return int2(0, face * faceSize);
    } else if (layout == 2) {
        // 6x1 horizontal strip: F, R, B, L, U, D
        return int2(face * faceSize, 0);
    } else if (layout == 3) {
        // 1x6 vertical strip
        return int2(0, face * faceSize);
    } else if (layout == 4) {
        // 4x3 horizontal cross:
        //      [U]
        // [L]  [F]  [R]  [B]
        //      [D]
        switch (face) {
            case 4: return int2(faceSize, 0);
            case 3: return int2(0, faceSize);
            case 0: return int2(faceSize, faceSize);
            case 1: return int2(2 * faceSize, faceSize);
            case 2: return int2(3 * faceSize, faceSize);
            default: return int2(faceSize, 2 * faceSize);
        }
    } else {
        // 3x4 vertical cross:
        //      [U]
        // [L]  [F]  [R]
        //      [D]
        //      [B]
        switch (face) {
            case 4: return int2(faceSize, 0);
            case 3: return int2(0, faceSize);
            case 0: return int2(faceSize, faceSize);
            case 1: return int2(2 * faceSize, faceSize);
            case 5: return int2(faceSize, 2 * faceSize);
            default: return int2(faceSize, 3 * faceSize);
        }
    }
}

inline float4 sampleEquiLanczos3(
    const device uchar4 *buf8,
    const device ushort4 *buf16,
    int width,
    int height,
    int is16Bit,
    float2 uv
) {
    float fx = uv.x * float(width) - 0.5f;
    float fy = uv.y * float(height) - 0.5f;
    int ix0 = int(floor(fx));
    int iy0 = int(floor(fy));

    float wx[6];
    float wy[6];
    for (int i = 0; i < 6; ++i) {
        wx[i] = lanczos3(fx - float(ix0 - 2 + i));
        wy[i] = lanczos3(fy - float(iy0 - 2 + i));
    }

    float4 accum = float4(0.0f);
    float wSum = 0.0f;

    for (int j = 0; j < 6; ++j) {
        int y = clamp(iy0 - 2 + j, 0, height - 1);
        float wj = wy[j];
        int rowOffset = y * width;
        for (int i = 0; i < 6; ++i) {
            int x = (ix0 - 2 + i) % width;
            if (x < 0) x += width;
            float w = wx[i] * wj;
            accum += readPixel(buf8, buf16, rowOffset + x, is16Bit) * w;
            wSum += w;
        }
    }
    return (wSum > 1e-6f) ? (accum / wSum) : float4(0.0f, 0.0f, 0.0f, 1.0f);
}

inline float4 sampleRectilinearLanczos3(
    const device uchar4 *buf8,
    const device ushort4 *buf16,
    int width,
    int height,
    int is16Bit,
    float px,
    float py
) {
    int ix0 = int(floor(px));
    int iy0 = int(floor(py));

    float wx[6];
    float wy[6];
    for (int i = 0; i < 6; ++i) {
        wx[i] = lanczos3(px - float(ix0 - 2 + i));
        wy[i] = lanczos3(py - float(iy0 - 2 + i));
    }

    float4 accum = float4(0.0f);
    float wSum = 0.0f;

    for (int j = 0; j < 6; ++j) {
        int y = clamp(iy0 - 2 + j, 0, height - 1);
        float wj = wy[j];
        int rowOffset = y * width;
        for (int i = 0; i < 6; ++i) {
            int x = clamp(ix0 - 2 + i, 0, width - 1);
            float w = wx[i] * wj;
            accum += readPixel(buf8, buf16, rowOffset + x, is16Bit) * w;
            wSum += w;
        }
    }
    return (wSum > 1e-6f) ? (accum / wSum) : float4(0.0f, 0.0f, 0.0f, 1.0f);
}

inline float4 sampleCubeLanczos3(
    const device uchar4 *buf8,
    const device ushort4 *buf16,
    int bufWidth,
    int faceSize,
    int layout,
    int is16Bit,
    float3 dir
) {
    int face = 0;
    float2 fuv = float2(0.5f);
    dirToCubeFaceUV(dir, face, fuv);

    float fx = fuv.x * float(faceSize) - 0.5f;
    float fy = fuv.y * float(faceSize) - 0.5f;
    int ix0 = int(floor(fx));
    int iy0 = int(floor(fy));

    float wx[6];
    float wy[6];
    for (int i = 0; i < 6; ++i) {
        wx[i] = lanczos3(fx - float(ix0 - 2 + i));
        wy[i] = lanczos3(fy - float(iy0 - 2 + i));
    }

    float4 accum = float4(0.0f);
    float wSum = 0.0f;

    for (int j = 0; j < 6; ++j) {
        int sy = iy0 - 2 + j;
        float wj = wy[j];
        for (int i = 0; i < 6; ++i) {
            int sx = ix0 - 2 + i;
            float w = wx[i] * wj;

            int targetFace = face;
            int tx = sx;
            int ty = sy;

            if (sx < 0 || sx >= faceSize || sy < 0 || sy >= faceSize) {
                float2 outUV = float2((float(sx) + 0.5f) / float(faceSize), (float(sy) + 0.5f) / float(faceSize));
                float3 adjDir = cubeFaceUVToDir(face, outUV);
                float2 adjUV;
                dirToCubeFaceUV(adjDir, targetFace, adjUV);
                tx = clamp(int(floor(adjUV.x * float(faceSize))), 0, faceSize - 1);
                ty = clamp(int(floor(adjUV.y * float(faceSize))), 0, faceSize - 1);
            }

            int2 off = cubeFacePixelOffset(targetFace, layout, faceSize);
            int idx = (off.y + ty) * bufWidth + (off.x + tx);
            accum += readPixel(buf8, buf16, idx, is16Bit) * w;
            wSum += w;
        }
    }
    return (wSum > 1e-6f) ? (accum / wSum) : float4(0.0f, 0.0f, 0.0f, 1.0f);
}

kernel void exportPatchKernel(
    const device uchar4 *src8 [[buffer(0)]],
    const device ushort4 *src16 [[buffer(1)]],
    device uchar4 *dst8 [[buffer(2)]],
    device ushort4 *dst16 [[buffer(3)]],
    constant PatchUniforms &u [[buffer(4)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (int(gid.x) >= u.dstWidth || int(gid.y) >= u.dstHeight) return;

    float nx = (2.0f * (float(gid.x) + 0.5f) / float(u.dstWidth)) - 1.0f;
    float ny = 1.0f - (2.0f * (float(gid.y) + 0.5f) / float(u.dstHeight));
    float3 dir = normalize(u.camForward + (nx * u.tanHalfFov) * u.camRight + (ny * u.tanHalfFov) * u.camUp);

    float4 col;
    if (u.cubeLayout == 0) {
        float2 uv = dirToEquiUV(dir);
        col = sampleEquiLanczos3(src8, src16, u.srcWidth, u.srcHeight, u.is16Bit, uv);
    } else {
        col = sampleCubeLanczos3(src8, src16, u.srcWidth, u.faceSize, u.cubeLayout, u.is16Bit, dir);
    }
    col.a = 1.0f;

    int dstIdx = int(gid.y) * u.dstWidth + int(gid.x);
    writePixel(dst8, dst16, dstIdx, col, u.is16Bit);
}

inline float computeFeatherWeight(float nx, float ny, float featherWidth) {
    float edgeDist = 1.0f - max(abs(nx), abs(ny));
    if (edgeDist <= 0.0f) return 0.0f;
    if (edgeDist >= featherWidth) return 1.0f;
    float t = edgeDist / featherWidth;
    return t * t * (3.0f - 2.0f * t);
}

kernel void importEquiPatchKernel(
    const device uchar4 *patch8 [[buffer(0)]],
    const device ushort4 *patch16 [[buffer(1)]],
    device uchar4 *pano8 [[buffer(2)]],
    device ushort4 *pano16 [[buffer(3)]],
    constant PatchUniforms &u [[buffer(4)]],
    uint2 gid [[thread_position_in_grid]]
) {
    // Here dstWidth/dstHeight = full panorama dimensions; srcWidth/srcHeight = patch dimensions
    if (int(gid.x) >= u.dstWidth || int(gid.y) >= u.dstHeight) return;

    float2 uv = float2((float(gid.x) + 0.5f) / float(u.dstWidth), (float(gid.y) + 0.5f) / float(u.dstHeight));
    float3 dir = equiUVToDir(uv);

    float df = dot(dir, u.camForward);
    if (df <= 0.001f) return;

    float nx = dot(dir, u.camRight) / (df * u.tanHalfFov);
    float ny = dot(dir, u.camUp) / (df * u.tanHalfFov);
    if (abs(nx) >= 1.0f || abs(ny) >= 1.0f) return;

    float w = computeFeatherWeight(nx, ny, u.featherWidth);
    if (w <= 0.0f) return;

    float px = (nx + 1.0f) * 0.5f * float(u.srcWidth) - 0.5f;
    float py = (1.0f - ny) * 0.5f * float(u.srcHeight) - 0.5f;

    float4 patchCol = sampleRectilinearLanczos3(patch8, patch16, u.srcWidth, u.srcHeight, u.is16Bit, px, py);
    int panoIdx = int(gid.y) * u.dstWidth + int(gid.x);
    float4 origCol = readPixel(pano8, pano16, panoIdx, u.is16Bit);

    float4 blended = mix(origCol, patchCol, w);
    blended.a = 1.0f;
    writePixel(pano8, pano16, panoIdx, blended, u.is16Bit);
}

kernel void importCubePatchKernel(
    const device uchar4 *patch8 [[buffer(0)]],
    const device ushort4 *patch16 [[buffer(1)]],
    device uchar4 *pano8 [[buffer(2)]],
    device ushort4 *pano16 [[buffer(3)]],
    constant PatchUniforms &u [[buffer(4)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (int(gid.x) >= u.dstWidth || int(gid.y) >= u.dstHeight) return;

    int pxX = int(gid.x);
    int pxY = int(gid.y);
    int face = -1;
    float2 fuv = float2(0.0f);

    if (u.cubeLayout == 1) {
        face = pxY / u.faceSize;
        int localY = pxY % u.faceSize;
        if (face < 0 || face > 5) return;
        fuv = float2((float(pxX) + 0.5f) / float(u.faceSize), (float(localY) + 0.5f) / float(u.faceSize));
    } else {
        for (int f = 0; f < 6; ++f) {
            int2 off = cubeFacePixelOffset(f, u.cubeLayout, u.faceSize);
            if (pxX >= off.x && pxX < off.x + u.faceSize && pxY >= off.y && pxY < off.y + u.faceSize) {
                face = f;
                fuv = float2((float(pxX - off.x) + 0.5f) / float(u.faceSize), (float(pxY - off.y) + 0.5f) / float(u.faceSize));
                break;
            }
        }
        if (face < 0) return;
    }

    float3 dir = cubeFaceUVToDir(face, fuv);
    float df = dot(dir, u.camForward);
    if (df <= 0.001f) return;

    float nx = dot(dir, u.camRight) / (df * u.tanHalfFov);
    float ny = dot(dir, u.camUp) / (df * u.tanHalfFov);
    if (abs(nx) >= 1.0f || abs(ny) >= 1.0f) return;

    float w = computeFeatherWeight(nx, ny, u.featherWidth);
    if (w <= 0.0f) return;

    float px = (nx + 1.0f) * 0.5f * float(u.srcWidth) - 0.5f;
    float py = (1.0f - ny) * 0.5f * float(u.srcHeight) - 0.5f;

    float4 patchCol = sampleRectilinearLanczos3(patch8, patch16, u.srcWidth, u.srcHeight, u.is16Bit, px, py);
    int panoIdx = pxY * u.dstWidth + pxX;
    float4 origCol = readPixel(pano8, pano16, panoIdx, u.is16Bit);

    float4 blended = mix(origCol, patchCol, w);
    blended.a = 1.0f;
    writePixel(pano8, pano16, panoIdx, blended, u.is16Bit);
}
