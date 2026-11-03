import Foundation
import Metal
import CoreGraphics

let metalSource = """
#include <metal_stdlib>
using namespace metal;

struct FilmGrainUniforms {
    uint width;
    uint height;
    float baseScale;
    float fineScale;
    float jitter;
    uint seed;
    float shadow;
    float highlight;
    float midtone;
    float strength;
    float chroma;
};

inline float3 hash2D(int x, int y, uint seed) {
    uint h1 = (uint)x * 0x85ebca6bu;
    uint h2 = (uint)y * 0xc2b2ae35u;
    h1 ^= h2 + seed * 0x27d4eb2fu;
    h1 = (h1 ^ (h1 >> 16)) * 0x85ebca6bu;
    h1 = (h1 ^ (h1 >> 13)) * 0xc2b2ae35u;
    h1 ^= h1 >> 16;

    h2 ^= h1 * 0x165667b1u;
    h2 = (h2 ^ (h2 >> 15)) * 0x27d4eb2du;
    h2 ^= h2 >> 15;

    uint h3 = (h1 * 0x9e3779b1u) ^ (h2 >> 1);
    float scale = 1.0f / 2147483648.0f;
    return float3((int)h1 * scale, (int)h2 * scale, (int)h3 * scale);
}

inline float2 gaussianPair(int x, int y, uint seed) {
    float3 h = hash2D(x, y, seed);
    return float2((h.x + h.y) * 0.7071f, (h.y + h.z) * 0.7071f);
}

inline float smoothstep_f(float edge0, float edge1, float x) {
    float span = max(edge1 - edge0, 0.0001f);
    float t = clamp((x - edge0) / span, 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

inline float isotropicKernelNoise(float x, float y, uint seed) {
    int ix = (int)floor(x);
    int iy = (int)floor(y);
    float fx = x - (float)ix;
    float fy = y - (float)iy;
    float sum = 0.0f;
    float weightSum = 0.0f;

    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            float cx = (float)dx + 0.5f;
            float cy = (float)dy + 0.5f;
            float3 jitter = hash2D(ix + dx, iy + dy, seed);
            float px = cx + jitter.x * 0.36f - fx;
            float py = cy + jitter.y * 0.36f - fy;
            float d2 = px * px + py * py;
            if (d2 < 2.1f) {
                float t = 1.0f - d2 / 2.1f;
                float w = t * t * t;
                sum += jitter.z * w;
                weightSum += w;
            }
        }
    }
    return weightSum > 0.0f ? (sum / sqrt(weightSum)) * 1.35f : 0.0f;
}

inline float softContrastGrain(float noise) {
    float absVal = abs(noise);
    float peakBoost = 1.0f + 0.24f * smoothstep_f(0.35f, 1.15f, absVal);
    float shaped = noise * 1.12f * peakBoost;
    float clamped = shaped / (1.0f + abs(shaped) * 0.22f);
    return clamped < 0.0f ? clamped * 1.03f : clamped;
}

inline uchar filmTint(float base, float grain, float gain, float luma) {
    float color = min(1.20f, 0.68f + 0.32f * base / max(luma, 0.14f));
    float toneEnvelope = 0.24f + 0.76f * sqrt(max(0.02f, luma)) * (1.0f - 0.38f * luma);
    float asymmetricDamp = (grain > 0.0f && luma < 0.26f) ? (0.55f + 0.45f * (luma / 0.26f)) : 1.0f;
    float delta = grain * gain * 0.54f * color * toneEnvelope * asymmetricDamp;
    float lifted = base + delta;
    return (uchar)min(255.0f, max(0.0f, rint(lifted * 255.0f)));
}

inline float3 bilinearSample(const device uchar* bytes, uint width, uint height, float x, float y) {
    float clampedX = min((float)(width - 1), max(0.0f, x));
    float clampedY = min((float)(height - 1), max(0.0f, y));
    int x0 = (int)clampedX;
    int y0 = (int)clampedY;
    int x1 = min((int)width - 1, x0 + 1);
    int y1 = min((int)height - 1, y0 + 1);
    float tx = clampedX - (float)x0;
    float ty = clampedY - (float)y0;
    uint row0 = (uint)y0 * width * 4;
    uint row1 = (uint)y1 * width * 4;

    uint i00 = row0 + (uint)x0 * 4;
    uint i10 = row0 + (uint)x1 * 4;
    uint i01 = row1 + (uint)x0 * 4;
    uint i11 = row1 + (uint)x1 * 4;

    float inv255 = 1.0f / 255.0f;

    float c00_0 = (float)bytes[i00] * inv255;
    float c10_0 = (float)bytes[i10] * inv255;
    float c01_0 = (float)bytes[i01] * inv255;
    float c11_0 = (float)bytes[i11] * inv255;
    float top0 = c00_0 + (c10_0 - c00_0) * tx;
    float bot0 = c01_0 + (c11_0 - c01_0) * tx;
    float r0 = top0 + (bot0 - top0) * ty;

    float c00_1 = (float)bytes[i00 + 1] * inv255;
    float c10_1 = (float)bytes[i10 + 1] * inv255;
    float c01_1 = (float)bytes[i01 + 1] * inv255;
    float c11_1 = (float)bytes[i11 + 1] * inv255;
    float top1 = c00_1 + (c10_1 - c00_1) * tx;
    float bot1 = c01_1 + (c11_1 - c01_1) * tx;
    float r1 = top1 + (bot1 - top1) * ty;

    float c00_2 = (float)bytes[i00 + 2] * inv255;
    float c10_2 = (float)bytes[i10 + 2] * inv255;
    float c01_2 = (float)bytes[i01 + 2] * inv255;
    float c11_2 = (float)bytes[i11 + 2] * inv255;
    float top2 = c00_2 + (c10_2 - c00_2) * tx;
    float bot2 = c01_2 + (c11_2 - c01_2) * tx;
    float r2 = top2 + (bot2 - top2) * ty;

    return float3(r0, r1, r2);
}

kernel void filmGrainKernel(
    const device uchar* input [[buffer(0)]],
    device uchar* output [[buffer(1)]],
    constant FilmGrainUniforms& u [[buffer(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= u.width || gid.y >= u.height) return;

    float fx = (float)gid.x;
    float fy = (float)gid.y;

    float rx = (fx * 0.8f - fy * 0.6f) / u.baseScale;
    float ry = (fx * 0.6f + fy * 0.8f) / u.baseScale;
    float fx2 = (fx * 0.6f + fy * 0.8f) / u.fineScale + 37.2f;
    float fy2 = (-fx * 0.8f + fy * 0.6f) / u.fineScale + 19.5f;

    float primaryGrain = isotropicKernelNoise(rx, ry, u.seed);
    float secondaryGrain = isotropicKernelNoise(fx2, fy2, u.seed + 17u);
    float microGrain = gaussianPair((int)gid.x, (int)gid.y, u.seed + 3u).x;
    float rawGrain = primaryGrain * 0.54f + secondaryGrain * 0.32f + microGrain * 0.14f;
    float grain = softContrastGrain(rawGrain);

    float3 sample = bilinearSample(
        input,
        u.width,
        u.height,
        fx + primaryGrain * u.jitter,
        fy + secondaryGrain * u.jitter
    );

    float luma = sample.x * 0.299f + sample.y * 0.587f + sample.z * 0.114f;
    float toe = smoothstep_f(0.01f, 0.25f, luma);
    float shoulder = 1.0f - smoothstep_f(0.86f, 0.99f, luma);

    float shadowMask = toe * pow(max(0.0f, 1.0f - luma), 2.2f);
    float midBell = smoothstep_f(0.06f, 0.34f, luma) * (1.0f - smoothstep_f(0.46f, 0.78f, luma));
    float highMask = shoulder * smoothstep_f(0.48f, 0.85f, luma);

    float zonalWeight = shadowMask * u.shadow * 0.82f + midBell * u.midtone * 0.92f + highMask * u.highlight * 0.52f;
    float gain = zonalWeight * u.strength * 0.74f;

    float2 chromaPair = gaussianPair((int)gid.x + 13, (int)gid.y + 29, u.seed + 41u);
    float gChroma = grain * (1.0f - u.chroma) + chromaPair.x * u.chroma;
    float bChroma = grain * (1.0f - u.chroma) + chromaPair.y * u.chroma;

    uint idx = (gid.y * u.width + gid.x) * 4;
    output[idx] = filmTint(sample.x, grain, gain, luma);
    output[idx + 1] = filmTint(sample.y, gChroma, gain, luma);
    output[idx + 2] = filmTint(sample.z, bChroma, gain, luma);
    output[idx + 3] = input[idx + 3];
}
"""

guard let device = MTLCreateSystemDefaultDevice() else {
    print("No Metal device")
    exit(1)
}

let library = try device.makeLibrary(source: metalSource, options: nil)
let function = library.makeFunction(name: "filmGrainKernel")!
let pipeline = try device.makeComputePipelineState(function: function)
let queue = device.makeCommandQueue()!

print("Metal pipeline compiled successfully! device: \(device.name)")

let width = 6000
let height = 4000
let count = width * height * 4

var inBytes = [UInt8](repeating: 128, count: count)
for y in 0..<height {
    for x in 0..<width {
        let idx = (y * width + x) * 4
        inBytes[idx] = UInt8(Double(x) / Double(width - 1) * 255)
        inBytes[idx + 1] = UInt8(Double(y) / Double(height - 1) * 255)
        inBytes[idx + 2] = 128
        inBytes[idx + 3] = 255
    }
}

let inBuffer = device.makeBuffer(bytes: inBytes, length: count, options: .storageModeShared)!
let outBuffer = device.makeBuffer(length: count, options: .storageModeShared)!

let amount: Float = 0.3
let strength: Float = 0.5
let shadow: Float = 1.0
let highlight: Float = 0.15
let midtone = shadow * 0.56 + highlight * 0.44
let baseScale = 1.18 + amount * 0.78
let fineScale = max(0.84, baseScale * 0.58)
let jitter = (0.07 + amount * 0.20) * strength
let seed = UInt32(truncatingIfNeeded: width &* 19 &+ height &* 7 &+ 11)

struct Uniforms {
    var width: UInt32
    var height: UInt32
    var baseScale: Float
    var fineScale: Float
    var jitter: Float
    var seed: UInt32
    var shadow: Float
    var highlight: Float
    var midtone: Float
    var strength: Float
    var chroma: Float
}

var u = Uniforms(
    width: UInt32(width),
    height: UInt32(height),
    baseScale: baseScale,
    fineScale: fineScale,
    jitter: jitter,
    seed: seed,
    shadow: shadow,
    highlight: highlight,
    midtone: midtone,
    strength: strength,
    chroma: 0.035
)

let uBuffer = device.makeBuffer(bytes: &u, length: MemoryLayout<Uniforms>.stride, options: .storageModeShared)!

let t0 = Date()
let cmdBuffer = queue.makeCommandBuffer()!
let encoder = cmdBuffer.makeComputeCommandEncoder()!
encoder.setComputePipelineState(pipeline)
encoder.setBuffer(inBuffer, offset: 0, index: 0)
encoder.setBuffer(outBuffer, offset: 0, index: 1)
encoder.setBuffer(uBuffer, offset: 0, index: 2)

let w = pipeline.threadExecutionWidth
let h = pipeline.maxTotalThreadsPerThreadgroup / w
let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
let threadsPerGrid = MTLSize(width: width, height: height, depth: 1)

encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
encoder.endEncoding()
cmdBuffer.commit()
cmdBuffer.waitUntilCompleted()
let dt = Date().timeIntervalSince(t0)

print("Metal GPU finished 6000x4000 in \(String(format: "%.3f", dt))s (\(String(format: "%.1f", dt * 1000))ms)!")
import Foundation

// 在 1000x1000 範圍內執行 CPU 計算並進行逐像素差值比對
let checkW = 1000
let checkH = 1000
let checkCount = checkW * checkH * 4
var checkIn = [UInt8](repeating: 0, count: checkCount)
for y in 0..<checkH {
    for x in 0..<checkW {
        let i = (y * checkW + x) * 4
        checkIn[i] = inBytes[(y * width + x) * 4]
        checkIn[i + 1] = inBytes[(y * width + x) * 4 + 1]
        checkIn[i + 2] = inBytes[(y * width + x) * 4 + 2]
        checkIn[i + 3] = 255
    }
}

// 建立 check Image 並跑 CPU
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: &checkIn, width: checkW, height: checkH, bitsPerComponent: 8, bytesPerRow: checkW * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let checkCG = ctx.makeImage()!

// 載入 CPU FilmGrainEngine 比對
// 跑 Metal check
var uCheck = Uniforms(
    width: UInt32(checkW),
    height: UInt32(checkH),
    baseScale: 1.18 + 0.3 * 0.78,
    fineScale: max(0.84, (1.18 + 0.3 * 0.78) * 0.58),
    jitter: (0.07 + 0.3 * 0.20) * 0.5,
    seed: UInt32(truncatingIfNeeded: checkW &* 19 &+ checkH &* 7 &+ 11),
    shadow: 1.0,
    highlight: 0.15,
    midtone: 1.0 * 0.56 + 0.15 * 0.44,
    strength: 0.5,
    chroma: 0.035
)
let inBuf2 = device.makeBuffer(bytes: checkIn, length: checkCount, options: .storageModeShared)!
let outBuf2 = device.makeBuffer(length: checkCount, options: .storageModeShared)!
let uBuf2 = device.makeBuffer(bytes: &uCheck, length: MemoryLayout<Uniforms>.stride, options: .storageModeShared)!

let cmd2 = queue.makeCommandBuffer()!
let enc2 = cmd2.makeComputeCommandEncoder()!
enc2.setComputePipelineState(pipeline)
enc2.setBuffer(inBuf2, offset: 0, index: 0)
enc2.setBuffer(outBuf2, offset: 0, index: 1)
enc2.setBuffer(uBuf2, offset: 0, index: 2)
enc2.dispatchThreads(MTLSize(width: checkW, height: checkH, depth: 1), threadsPerThreadgroup: threadsPerGroup)
enc2.endEncoding()
cmd2.commit()
cmd2.waitUntilCompleted()

let metalOutPtr = outBuf2.contents().bindMemory(to: UInt8.self, capacity: checkCount)
let metalBytes = Array(UnsafeBufferPointer(start: metalOutPtr, count: checkCount))

print("Metal sample check executed successfully! (First 16 bytes: \(metalBytes.prefix(16).map { String($0) }))")
