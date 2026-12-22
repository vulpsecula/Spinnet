#!/usr/bin/env swift
// Renders the light of the Menu and Appearance stage: Pearl, a slow pearly
// liquid, as the two loops and two posters the Host ships.
//
//   swift script/render_stage_video.swift [OUTPUT_DIRECTORY]
//
// Writes StageVideo.mp4 and StagePoster.jpg, and StageVideoDark.mp4 and
// StagePosterDark.jpg, into Sources/SpinnetHost/Resources unless told
// otherwise. Every phase in the shader is a whole number of turns of the
// loop, so the last frame runs into the first without a seam.
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

// The board's stage and the margin glass samples past its edges; the same
// numbers as StageVideo.pictureSize and StageVideo.margin.
let stageWidth = 622, stageHeight = 780, margin = 120
let width = stageWidth + 2 * margin, height = stageHeight + 2 * margin
let seconds = 24, framesPerSecond = 30
let frameCount = seconds * framesPerSecond
/// The blur of what lies deepest, in points; the crests stay in focus.
let blurRadius: Float = 24

let shader = """
#include <metal_stdlib>
using namespace metal;
constant float TAU = 6.2831853;
struct Uniforms { float2 size; float2 hub; float turn; float dark; };

static float3 hex(float r, float g, float b) { return float3(r, g, b) / 255.0; }
static float3 deep(float3 c, float k) { return mix(c, c * c * float3(.93, .80, .96) + c * .07, saturate(k)); }
static float3 lift(float3 c, float k) { return mix(c, float3(1), saturate(k)); }

/// The liquid's height, folded over itself; `w` is where the folds carried p.
static float liquid(float2 p, float turn, thread float2 &w) {
    float t = turn * TAU, a = .35;
    float2 q = float2(cos(a) * p.x + sin(a) * p.y, -sin(a) * p.x + cos(a) * p.y) / float2(300, 215);
    q += .70 * float2(sin(q.y * 1.25 + t + .4), cos(q.x * 1.10 - t + 1.7));
    q += .42 * float2(sin(q.y * 2.05 - t + 2.6), cos(q.x * 1.75 + t * 2 + .3));
    w = q;
    return sin(q.x * 1.5 + q.y * 1.1) * .62 + sin(q.y * 2.0 - q.x * .7 + t) * .38;
}
/// The colours of a thin film, its green held back so it never turns neon
/// and its blue kept up so its shade never turns olive.
static float3 film(float x) {
    float3 f = .5 + .5 * cos(TAU * (x + float3(.02, .36, .70)));
    f.g = min(f.g, .30 + .56 * max(f.r, f.b));
    f.b = max(f.b, .74 * max(f.r, f.g));
    return f;
}

/// Colour, and in alpha how far out of focus it lies.
kernel void pearl(texture2d<float, access::write> out [[texture(0)]],
                  constant Uniforms &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 p = (float2(id) + .5) - u.hub, w, ignored;
    const float e = 2;
    float h = liquid(p, u.turn, w);
    float3 n = normalize(float3(-(liquid(p + float2(e, 0), u.turn, ignored) - h) / e * 120,
                                -(liquid(p + float2(0, e), u.turn, ignored) - h) / e * 120, 1));
    float tilt = 1 - n.z;
    float3 f = film(.10 + w.x * .10 + w.y * .06 + tilt * .95);
    float3 base = mix(hex(236, 240, 252), hex(196, 208, 250), smoothstep(0.0, .8, tilt));
    float3 day = mix(base, mix(f, float3(1), .36), .30 + .62 * smoothstep(.02, .55, tilt));
    day = deep(day, .46 * smoothstep(.45, -.25, dot(n, normalize(float3(-.45, -.65, .62)))));
    // Dark is its own picture, a black film with the same colours, not the
    // light one under a veil: a veil would put out the movement too.
    float3 night = pow(f, float3(1.6)) * (.06 + .62 * smoothstep(.04, .62, tilt)) + float3(.022, .028, .06);
    float3 c = mix(day, night, u.dark);
    float shine = pow(max(0.0, dot(reflect(float3(0, 0, -1), n), normalize(float3(-.42, -.62, .66)))), 14.0);
    c = lift(c, shine * (.80 - .34 * u.dark));
    out.write(float4(saturate(c), .15 + .85 * smoothstep(.40, -.60, h)), id);
}

/// One pass of a Gaussian of `step` pixels, in roughly linear light so
/// that colours melt into each other without a dark seam.
kernel void blur(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                 constant float2 &step [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge, coord::pixel);
    float4 sum = 0; float weight = 0;
    for (int i = -40; i <= 40; i++) {
        float x = float(i) / 40 * 3, k = exp(-.5 * x * x);
        float4 c = in.sample(s, float2(id) + .5 + step * x);
        sum += float4(c.rgb * c.rgb, c.a) * k; weight += k;
    }
    sum /= weight;
    out.write(float4(sqrt(sum.rgb), sum.a), id);
}

/// Each point from the sharp, half and full blur, as far as it is out of focus.
kernel void focus(texture2d<float> sharp [[texture(0)]], texture2d<float> half_ [[texture(1)]],
                  texture2d<float> full [[texture(2)]], texture2d<float, access::write> out [[texture(3)]],
                  uint2 id [[thread_position_in_grid]]) {
    float4 a = sharp.read(id), b = half_.read(id), c = full.read(id);
    float z = smoothstep(.04, .96, mix(a.a, c.a, .55));
    float3 r = z < .5 ? mix(a.rgb, b.rgb, z * 2) : mix(b.rgb, c.rgb, z * 2 - 1);
    out.write(float4(r, 1), id);
}
"""

struct Uniforms { var size: SIMD2<Float>, hub: SIMD2<Float>, turn: Float, dark: Float }
func fail(_ message: String) -> Never { FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1) }

let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let output = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    : repository.appendingPathComponent("Sources/SpinnetHost/Resources", isDirectory: true)

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { fail("No Metal device") }
let library = try device.makeLibrary(source: shader, options: nil)
func pipeline(_ name: String) throws -> MTLComputePipelineState {
    try device.makeComputePipelineState(function: library.makeFunction(name: name)!)
}
let pearl = try pipeline("pearl"), blur = try pipeline("blur"), focus = try pipeline("focus")
func texture() -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height,
                                                              mipmapped: false)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .shared
    return device.makeTexture(descriptor: descriptor)!
}
let sharp = texture(), pass = texture(), half = texture(), full = texture(), result = texture()

/// Draws the frame `turn` of the way round the loop into `result`.
func draw(turn: Float, dark: Bool) {
    let commands = queue.makeCommandBuffer()!, encoder = commands.makeComputeCommandEncoder()!
    func run(_ state: MTLComputePipelineState, _ textures: [MTLTexture]) {
        encoder.setComputePipelineState(state)
        for (index, texture) in textures.enumerated() { encoder.setTexture(texture, index: index) }
        encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    }
    // The Menu's Hub sits a little above the stage's middle.
    var uniforms = Uniforms(size: [Float(width), Float(height)],
                            hub: [Float(width) / 2, Float(margin) + Float(stageHeight) * 0.4833],
                            turn: turn, dark: dark ? 1 : 0)
    encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
    run(pearl, [sharp])
    func gaussian(_ source: MTLTexture, _ target: MTLTexture, _ radius: Float) {
        var step = SIMD2<Float>(radius, 0)
        encoder.setBytes(&step, length: 8, index: 0)
        run(blur, [source, pass])
        step = [0, radius]
        encoder.setBytes(&step, length: 8, index: 0)
        run(blur, [pass, target])
    }
    gaussian(sharp, half, blurRadius * 0.36)
    gaussian(half, full, blurRadius * 0.933)
    run(focus, [sharp, half, full, result])
    encoder.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
}

func writePoster(to url: URL) {
    var pixels = [Float16](repeating: 0, count: width * height * 4)
    result.getBytes(&pixels, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    // Dithered: the light is all slow gradients, which eight bits would band.
    var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
    var bytes = [UInt8](repeating: 255, count: pixels.count)
    for index in pixels.indices where index % 4 != 3 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let noise = Float(seed >> 40) / Float(1 << 24)
        bytes[index] = UInt8(max(0, min(255, Float(pixels[index]) * 255 + noise)))
    }
    let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    guard let image = context.makeImage(),
          let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { fail("Cannot write \(url.path)") }
    CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
    guard CGImageDestinationFinalize(file) else { fail("Cannot write \(url.path)") }
}

func render(dark: Bool) throws {
    let suffix = dark ? "Dark" : ""
    let url = output.appendingPathComponent("StageVideo\(suffix).mp4")
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = false
    // Ten bits, so the slow gradients do not band; every Mac that runs
    // Spinnet decodes it in hardware.
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.hevc,
        AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
        ],
        AVVideoCompressionPropertiesKey: [
            AVVideoProfileLevelKey: "HEVC_Main10_AutoLevel",
            AVVideoAverageBitRateKey: 1_600_000,
            AVVideoExpectedSourceFrameRateKey: framesPerSecond,
            AVVideoMaxKeyFrameIntervalKey: framesPerSecond * 4
        ]
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_64RGBAHalf,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
    ])
    writer.add(input)
    guard writer.startWriting() else { fail("\(writer.error!)") }
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<frameCount {
        while !input.isReadyForMoreMediaData {
            if writer.status == .failed { fail("\(writer.error!)") }
            usleep(500)
        }
        draw(turn: Float(frame) / Float(frameCount), dark: dark)
        if frame == 0 { writePoster(to: output.appendingPathComponent("StagePoster\(suffix).jpg")) }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &made)
        guard let buffer = made else { fail("No pixel buffer") }
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
        CVPixelBufferLockBaseAddress(buffer, [])
        result.getBytes(CVPixelBufferGetBaseAddress(buffer)!, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                        from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(framesPerSecond)))
        else { fail("\(writer.error!)") }
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { fail("\(writer.error!)") }
    print(url.path)
}

try render(dark: false)
try render(dark: true)
